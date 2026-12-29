import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/models.dart';
import '../../core/perf_diagnostics.dart';
import '../../shared/dynamic_card.dart';
import '../auth/auth_provider.dart';
import 'feed_provider.dart';

class FeedPage extends ConsumerStatefulWidget {
  const FeedPage({super.key});

  @override
  ConsumerState<FeedPage> createState() => _FeedPageState();
}

class _FeedPageState extends ConsumerState<FeedPage> {
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    if (_scrollController.position.pixels >=
        _scrollController.position.maxScrollExtent - 400) {
      ref.read(feedProvider.notifier).fetchMore();
    }
  }

  Future<void> _handleLike(DynamicVideoItem item) async {
    try {
      await ref.read(feedProvider.notifier).toggleLike(item);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('点赞操作失败: $e')));
    }
  }

  Future<void> _handleAddToView(String bvid) async {
    try {
      await ref.read(feedProvider.notifier).addToView(bvid);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('已加入稍后再看'),
          duration: Duration(seconds: 2),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('操作失败: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final feedState = ref.watch(feedProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('关注动态'),
        actions: [
          ListenableBuilder(
            listenable: PerfDiagnostics.instance,
            builder: (context, _) {
              final enabled = PerfDiagnostics.instance.enabled;
              return IconButton(
                icon: Icon(
                  Icons.speed,
                  color: enabled ? const Color(0xFFFB7299) : null,
                ),
                tooltip: enabled ? '关闭性能/网络诊断' : '开启性能/网络诊断',
                onPressed: () => PerfDiagnostics.instance.toggle(),
              );
            },
          ),
          IconButton(
            icon: const Icon(Icons.watch_later_outlined),
            tooltip: '稍后再看',
            onPressed: () => context.push('/toview'),
          ),
          IconButton(
            icon: const Icon(Icons.history),
            tooltip: '观看历史',
            onPressed: () => context.push('/history'),
          ),
          IconButton(
            icon: const Icon(Icons.star_outline),
            tooltip: '我的收藏',
            onPressed: () => context.push('/favorite'),
          ),
          IconButton(
            icon: const Icon(Icons.search),
            tooltip: '搜索',
            onPressed: () => context.push('/search'),
          ),
          IconButton(
            icon: const Icon(Icons.logout),
            tooltip: '退出登录',
            onPressed: () async {
              final confirm = await showDialog<bool>(
                context: context,
                builder: (context) => AlertDialog(
                  title: const Text('退出登录'),
                  content: const Text('确定要退出当前账号吗？'),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(false),
                      child: const Text('取消'),
                    ),
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(true),
                      child: const Text(
                        '确认退出',
                        style: TextStyle(color: Colors.red),
                      ),
                    ),
                  ],
                ),
              );
              if (confirm == true) {
                await ref.read(authProvider.notifier).logout();
              }
            },
          ),
        ],
      ),
      body: Column(
        children: [
          if (feedState.isLoading && feedState.items.isNotEmpty)
            const LinearProgressIndicator(
              minHeight: 2,
              color: Color(0xFFFB7299),
              backgroundColor: Colors.transparent,
            ),
          if (feedState.groups.isNotEmpty) _buildGroupBar(feedState),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () => ref.read(feedProvider.notifier).refresh(),
              child: _buildBody(feedState),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGroupBar(FeedState state) {
    return Container(
      height: 46,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: Theme.of(context).scaffoldBackgroundColor,
        border: Border(
          bottom: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
        ),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 780),
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          children: [
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                label: const Text('全部关注'),
                selected: state.selectedTagId == null,
                onSelected: (_) =>
                    ref.read(feedProvider.notifier).selectGroup(null),
              ),
            ),
            ...state.groups.map((group) {
              final selected = state.selectedTagId == group.tagId;
              return Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text('${group.name} (${group.count})'),
                  selected: selected,
                  onSelected: (_) =>
                      ref.read(feedProvider.notifier).selectGroup(group.tagId),
                ),
              );
            }),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(FeedState state) {
    if ((state.isLoading && state.items.isEmpty) || state.isLoadingGroup) {
      return const Center(child: CircularProgressIndicator());
    }

    if (state.error != null && state.items.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text('加载失败: ${state.error}', textAlign: TextAlign.center),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: () => ref.read(feedProvider.notifier).refresh(),
                child: const Text('重试'),
              ),
            ],
          ),
        ),
      );
    }

    final visibleItems = state.visibleItems;
    if (visibleItems.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          const SizedBox(height: 120),
          Center(
            child: Column(
              children: [
                Text(
                  state.selectedTagId != null
                      ? '该分组在当前已加载的动态中暂无新投稿'
                      : '暂无关注动态',
                  style: const TextStyle(color: Colors.white54),
                ),
                if (state.hasMore && state.selectedTagId != null) ...[
                  const SizedBox(height: 12),
                  OutlinedButton(
                    onPressed: () =>
                        ref.read(feedProvider.notifier).fetchMore(),
                    child: const Text('继续加载更早动态'),
                  ),
                ],
              ],
            ),
          ),
        ],
      );
    }

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 780),
        child: ListView.builder(
          controller: _scrollController,
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.symmetric(vertical: 8),
          itemCount: visibleItems.length + (state.hasMore ? 1 : 0),
          itemBuilder: (context, index) {
            if (index == visibleItems.length) {
              return const Padding(
                padding: EdgeInsets.all(20.0),
                child: Center(child: CircularProgressIndicator()),
              );
            }

            final item = visibleItems[index];
            return DynamicCard(
              authorName: item.authorName,
              authorFace: item.authorFace,
              publishTime: item.publishTime,
              title: item.title,
              cover: item.cover,
              viewCount: item.viewCount,
              danmakuCount: item.danmakuCount,
              duration: item.duration,
              likeCount: item.likeCount,
              isLiked: item.isLiked,
              commentCount: item.commentCount,
              forwardCount: item.forwardCount,
              shareUrl: item.shareUrl,
              onAuthorTap: () {
                if (item.authorMid.isNotEmpty) {
                  context.push('/up/${item.authorMid}');
                }
              },
              onTap: () {
                if (item.bvid.isNotEmpty) {
                  context.push('/player/${item.bvid}');
                }
              },
              onLikeTap: () => _handleLike(item),
              onAddToView: item.bvid.isNotEmpty
                  ? () => _handleAddToView(item.bvid)
                  : null,
            );
          },
        ),
      ),
    );
  }
}
