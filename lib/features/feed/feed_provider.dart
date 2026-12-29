import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/models.dart';
import 'feed_cache.dart';
import 'feed_service.dart';

class FeedState {
  final bool isLoading;
  final bool isLoadingGroup;
  final String? error;
  final List<DynamicVideoItem> items;
  final String offset;
  final bool hasMore;
  final List<FollowGroup> groups;
  final int? selectedTagId;
  final Set<String>? activeGroupMids;

  const FeedState({
    this.isLoading = false,
    this.isLoadingGroup = false,
    this.error,
    this.items = const [],
    this.offset = '',
    this.hasMore = true,
    this.groups = const [],
    this.selectedTagId,
    this.activeGroupMids,
  });

  List<DynamicVideoItem> get visibleItems {
    if (selectedTagId == null || activeGroupMids == null) {
      return items;
    }
    return items
        .where((item) => activeGroupMids!.contains(item.authorMid))
        .toList();
  }

  FeedState copyWith({
    bool? isLoading,
    bool? isLoadingGroup,
    String? error,
    List<DynamicVideoItem>? items,
    String? offset,
    bool? hasMore,
    List<FollowGroup>? groups,
    int? selectedTagId,
    bool clearSelectedTag = false,
    Set<String>? activeGroupMids,
    bool clearActiveGroupMids = false,
    bool clearError = false,
  }) {
    return FeedState(
      isLoading: isLoading ?? this.isLoading,
      isLoadingGroup: isLoadingGroup ?? this.isLoadingGroup,
      error: clearError ? null : (error ?? this.error),
      items: items ?? this.items,
      offset: offset ?? this.offset,
      hasMore: hasMore ?? this.hasMore,
      groups: groups ?? this.groups,
      selectedTagId: clearSelectedTag
          ? null
          : (selectedTagId ?? this.selectedTagId),
      activeGroupMids: clearActiveGroupMids
          ? null
          : (activeGroupMids ?? this.activeGroupMids),
    );
  }
}

class FeedNotifier extends StateNotifier<FeedState> {
  final FeedService _service;
  final Map<int, Set<String>> _groupMidsCache = {};
  final Set<String> _likingIds = {};

  FeedNotifier(this._service) : super(const FeedState()) {
    _initWithCache();
  }

  /// 先用本地缓存秒开首屏，再后台并行拉取最新动态与关注分组
  Future<void> _initWithCache() async {
    final cached = await FeedCache.load();
    if (!mounted) return;
    if (cached.items.isNotEmpty || cached.groups.isNotEmpty) {
      state = state.copyWith(
        items: cached.items,
        groups: cached.groups,
      );
    }
    await refresh();
  }

  Future<void> refresh() async {
    if (!mounted) return;
    state = state.copyWith(isLoading: true, clearError: true);

    // 关注分组独立后台加载，不再阻塞主动态流首屏渲染
    if (state.groups.isEmpty) {
      unawaited(_loadGroupsInBackground());
    }

    try {
      final page = await _service.getVideoFeed(offset: '');
      if (!mounted) return;
      state = state.copyWith(
        isLoading: false,
        items: page.items,
        offset: page.offset,
        hasMore: page.hasMore,
      );
      unawaited(FeedCache.saveItems(page.items));
      await _ensureEnoughFilteredItems();
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  Future<void> _loadGroupsInBackground() async {
    final groups = await _service.getFollowGroups();
    if (!mounted || groups.isEmpty) return;
    state = state.copyWith(groups: groups);
    unawaited(FeedCache.saveGroups(groups));
  }

  Future<void> selectGroup(int? tagId) async {
    if (tagId == state.selectedTagId) return;
    if (tagId == null) {
      state = state.copyWith(
        clearSelectedTag: true,
        clearActiveGroupMids: true,
        isLoadingGroup: false,
      );
      return;
    }

    final cached = _groupMidsCache[tagId];
    if (cached != null) {
      state = state.copyWith(
        selectedTagId: tagId,
        activeGroupMids: cached,
        isLoadingGroup: false,
      );
      await _ensureEnoughFilteredItems();
      return;
    }

    state = state.copyWith(selectedTagId: tagId, isLoadingGroup: true);
    final mids = await _service.getGroupMemberMids(tagId);
    if (!mounted) return;
    _groupMidsCache[tagId] = mids;
    if (state.selectedTagId == tagId) {
      state = state.copyWith(activeGroupMids: mids, isLoadingGroup: false);
      await _ensureEnoughFilteredItems();
    }
  }

  Future<void> _ensureEnoughFilteredItems() async {
    if (state.selectedTagId == null) return;
    int extraPages = 0;
    while (mounted &&
        state.selectedTagId != null &&
        state.visibleItems.length < 8 &&
        state.hasMore &&
        !state.isLoading &&
        extraPages < 3) {
      extraPages++;
      await fetchMore();
    }
  }

  Future<void> fetchMore() async {
    if (state.isLoading || !state.hasMore || !mounted) return;

    state = state.copyWith(isLoading: true);
    try {
      final page = await _service.getVideoFeed(offset: state.offset);
      if (!mounted) return;
      state = state.copyWith(
        isLoading: false,
        items: [...state.items, ...page.items],
        offset: page.offset,
        hasMore: page.hasMore,
      );
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  /// 乐观更新点赞 / 取消点赞，点击瞬间变色反馈，失败自动回滚
  Future<bool> toggleLike(DynamicVideoItem item) async {
    final key = item.dynamicId.isNotEmpty ? item.dynamicId : item.bvid;
    if (_likingIds.contains(key)) return item.isLiked;
    _likingIds.add(key);

    final targetLiked = !item.isLiked;
    final nextCount = (item.likeCountNum + (targetLiked ? 1 : -1)).clamp(
      0,
      999999999,
    );

    _replaceItem(
      key,
      (curr) => curr.copyWith(isLiked: targetLiked, likeCountNum: nextCount),
    );

    try {
      await _service.toggleDynamicLike(item: item, like: targetLiked);
      return targetLiked;
    } catch (e) {
      if (mounted) {
        _replaceItem(
          key,
          (curr) => curr.copyWith(
            isLiked: item.isLiked,
            likeCountNum: item.likeCountNum,
          ),
        );
      }
      rethrow;
    } finally {
      _likingIds.remove(key);
    }
  }

  void _replaceItem(
    String key,
    DynamicVideoItem Function(DynamicVideoItem) updater,
  ) {
    final updated = state.items.map((it) {
      final itKey = it.dynamicId.isNotEmpty ? it.dynamicId : it.bvid;
      return itKey == key ? updater(it) : it;
    }).toList();
    state = state.copyWith(items: updated);
  }

  Future<void> addToView(String bvid) async {
    await _service.addToView(bvid);
  }
}

final feedProvider = StateNotifierProvider<FeedNotifier, FeedState>((ref) {
  return FeedNotifier(ref.read(feedServiceProvider));
});
