import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/models.dart';
import 'up_service.dart';

class UpSpaceState {
  final bool isLoading;
  final bool isLoadingVideos;
  final bool isTogglingFollow;
  final String? error;
  final Map<String, dynamic>? info;
  final Map<String, dynamic>? stat;
  final Map<String, dynamic>? relationStat;
  final bool isFollowing;
  final UpVideoOrder order;
  final String keyword;
  final List<VideoSummary> videos;
  final int page;
  final bool hasMore;

  const UpSpaceState({
    this.isLoading = false,
    this.isLoadingVideos = false,
    this.isTogglingFollow = false,
    this.error,
    this.info,
    this.stat,
    this.relationStat,
    this.isFollowing = false,
    this.order = UpVideoOrder.pubdate,
    this.keyword = '',
    this.videos = const [],
    this.page = 1,
    this.hasMore = true,
  });

  UpSpaceState copyWith({
    bool? isLoading,
    bool? isLoadingVideos,
    bool? isTogglingFollow,
    String? error,
    bool clearError = false,
    Map<String, dynamic>? info,
    Map<String, dynamic>? stat,
    Map<String, dynamic>? relationStat,
    bool? isFollowing,
    UpVideoOrder? order,
    String? keyword,
    List<VideoSummary>? videos,
    int? page,
    bool? hasMore,
  }) {
    return UpSpaceState(
      isLoading: isLoading ?? this.isLoading,
      isLoadingVideos: isLoadingVideos ?? this.isLoadingVideos,
      isTogglingFollow: isTogglingFollow ?? this.isTogglingFollow,
      error: clearError ? null : (error ?? this.error),
      info: info ?? this.info,
      stat: stat ?? this.stat,
      relationStat: relationStat ?? this.relationStat,
      isFollowing: isFollowing ?? this.isFollowing,
      order: order ?? this.order,
      keyword: keyword ?? this.keyword,
      videos: videos ?? this.videos,
      page: page ?? this.page,
      hasMore: hasMore ?? this.hasMore,
    );
  }
}

class UpNotifier extends StateNotifier<UpSpaceState> {
  final UpService _service;
  final String mid;

  UpNotifier(this._service, this.mid) : super(const UpSpaceState()) {
    loadData();
  }

  /// 并行拉取 UP 主信息、统计、关注态和投稿列表，显著缩短首屏耗时
  Future<void> loadData() async {
    if (!mounted) return;
    state = state.copyWith(
      isLoading: true,
      clearError: true,
      page: 1,
      hasMore: true,
    );
    try {
      final results = await Future.wait([
        _service.getUpInfo(mid),
        _service.getUpStat(mid),
        _service.getRelationStat(mid),
        _service.isFollowing(mid),
        _service.getUpVideos(
          mid,
          authorName: state.info?['name']?.toString() ?? '',
          page: 1,
          order: state.order,
          keyword: state.keyword,
        ),
      ]);

      if (!mounted) return;
      final info = results[0] as Map<String, dynamic>;
      final stat = results[1] as Map<String, dynamic>;
      final relationStat = results[2] as Map<String, dynamic>;
      final isFollowing = results[3] as bool;
      final rawVideos = results[4] as List<VideoSummary>;
      final authorName = info['name']?.toString() ?? '';
      final videos = rawVideos
          .map(
            (v) => VideoSummary(
              bvid: v.bvid,
              aid: v.aid,
              cid: v.cid,
              title: v.title,
              cover: v.cover,
              author: authorName.isNotEmpty ? authorName : v.author,
              authorMid: v.authorMid,
              viewCount: v.viewCount,
              duration: v.duration,
              date: v.date,
            ),
          )
          .toList();

      state = state.copyWith(
        isLoading: false,
        info: info,
        stat: stat,
        relationStat: relationStat,
        isFollowing: isFollowing,
        videos: videos,
        page: 1,
        hasMore: videos.length >= 30,
      );
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  Future<void> changeOrder(UpVideoOrder order) async {
    if (order == state.order || !mounted) return;
    state = state.copyWith(order: order);
    await _reloadVideos();
  }

  Future<void> searchVideos(String keyword) async {
    final trimmed = keyword.trim();
    if (trimmed == state.keyword || !mounted) return;
    state = state.copyWith(keyword: trimmed);
    await _reloadVideos();
  }

  Future<void> _reloadVideos() async {
    if (!mounted) return;
    state = state.copyWith(
      isLoadingVideos: true,
      clearError: true,
      page: 1,
      videos: const [],
      hasMore: true,
    );
    try {
      final videos = await _service.getUpVideos(
        mid,
        authorName: state.info?['name']?.toString() ?? '',
        page: 1,
        order: state.order,
        keyword: state.keyword,
      );
      if (!mounted) return;
      state = state.copyWith(
        isLoadingVideos: false,
        videos: videos,
        page: 1,
        hasMore: videos.length >= 30,
      );
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(isLoadingVideos: false, error: e.toString());
    }
  }

  Future<void> loadMore() async {
    if (state.isLoading || state.isLoadingVideos || !state.hasMore || !mounted) {
      return;
    }

    state = state.copyWith(isLoadingVideos: true);
    try {
      final nextPage = state.page + 1;
      final newVideos = await _service.getUpVideos(
        mid,
        authorName: state.info?['name']?.toString() ?? '',
        page: nextPage,
        order: state.order,
        keyword: state.keyword,
      );

      if (!mounted) return;
      state = state.copyWith(
        isLoadingVideos: false,
        videos: [...state.videos, ...newVideos],
        page: nextPage,
        hasMore: newVideos.length >= 30,
      );
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(isLoadingVideos: false, error: e.toString());
    }
  }

  Future<bool> toggleFollow() async {
    if (state.isTogglingFollow || !mounted) return state.isFollowing;
    final target = !state.isFollowing;
    state = state.copyWith(isTogglingFollow: true);
    try {
      await _service.modifyFollow(mid, follow: target);
      if (!mounted) return target;
      final currentFollower =
          (state.relationStat?['follower'] as num?)?.toInt();
      final updatedRelation = currentFollower != null
          ? <String, dynamic>{
              ...state.relationStat!,
              'follower': target
                  ? currentFollower + 1
                  : (currentFollower > 0 ? currentFollower - 1 : 0),
            }
          : state.relationStat;
      state = state.copyWith(
        isFollowing: target,
        isTogglingFollow: false,
        relationStat: updatedRelation,
      );
      return target;
    } catch (e) {
      if (!mounted) return state.isFollowing;
      state = state.copyWith(isTogglingFollow: false);
      rethrow;
    }
  }
}

final upProvider =
    StateNotifierProvider.autoDispose.family<UpNotifier, UpSpaceState, String>((
      ref,
      mid,
    ) {
      return UpNotifier(ref.read(upServiceProvider), mid);
    });
