import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/formatters.dart';
import '../../shared/image_cache_manager.dart';
import '../../shared/video_card.dart';
import 'up_provider.dart';
import 'up_service.dart';

class UpSpacePage extends ConsumerStatefulWidget {
  final String mid;

  const UpSpacePage({super.key, required this.mid});

  @override
  ConsumerState<UpSpacePage> createState() => _UpSpacePageState();
}

class _UpSpacePageState extends ConsumerState<UpSpacePage> {
  final ScrollController _scrollController = ScrollController();
  final TextEditingController _spaceSearchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _spaceSearchController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    if (_scrollController.position.pixels >=
        _scrollController.position.maxScrollExtent - 400) {
      ref.read(upProvider(widget.mid).notifier).loadMore();
    }
  }

  Future<void> _onToggleFollow() async {
    try {
      final nowFollowing = await ref
          .read(upProvider(widget.mid).notifier)
          .toggleFollow();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(nowFollowing ? '已关注该 UP 主' : '已取消关注'),
          duration: const Duration(seconds: 2),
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
    final upState = ref.watch(upProvider(widget.mid));

    return Scaffold(
      body: RefreshIndicator(
        onRefresh: () => ref.read(upProvider(widget.mid).notifier).loadData(),
        child: CustomScrollView(
          controller: _scrollController,
          slivers: [
            _buildAppBar(context, upState),
            if (upState.isLoading && upState.info == null)
              const SliverFillRemaining(
                child: Center(child: CircularProgressIndicator()),
              ),
            if (upState.error != null && upState.info == null)
              SliverFillRemaining(
                child: Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text('加载失败: ${upState.error}'),
                      const SizedBox(height: 12),
                      ElevatedButton(
                        onPressed: () => ref
                            .read(upProvider(widget.mid).notifier)
                            .loadData(),
                        child: const Text('重试'),
                      ),
                    ],
                  ),
                ),
              ),
            if (upState.info != null) ...[
              _buildHeader(upState),
              _buildFilterBar(upState),
              _buildVideoList(context, upState),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildAppBar(BuildContext context, UpSpaceState state) {
    return SliverAppBar(
      pinned: true,
      title: Text(state.info?['name']?.toString() ?? 'UP 主主页'),
    );
  }

  Widget _buildHeader(UpSpaceState state) {
    final info = state.info!;
    final follower = state.relationStat?['follower'];
    final archiveView = state.stat?['archive']?['view'];
    final likes = state.stat?['likes'];

    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                ClipOval(
                  child: CachedImage(
                    url: info['face']?.toString() ?? '',
                    width: 72,
                    height: 72,
                    thumbWidth: 160,
                    thumbHeight: 160,
                    fit: BoxFit.cover,
                    errorBuilder: (_) => CircleAvatar(
                      radius: 36,
                      backgroundColor: Colors.grey[800],
                      child: const Icon(Icons.person, size: 32),
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        info['name']?.toString() ?? '',
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        (info['sign']?.toString().isNotEmpty == true)
                            ? info['sign'].toString()
                            : '这个人很懒，什么都没有写',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.6),
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                state.isFollowing
                    ? OutlinedButton(
                        onPressed: state.isTogglingFollow
                            ? null
                            : _onToggleFollow,
                        child: const Text('已关注'),
                      )
                    : FilledButton(
                        onPressed: state.isTogglingFollow
                            ? null
                            : _onToggleFollow,
                        child: const Text('+ 关注'),
                      ),
              ],
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 20,
              runSpacing: 6,
              children: [
                if (follower != null)
                  _buildStatPill('粉丝', Formatters.formatCount(follower)),
                if (likes != null)
                  _buildStatPill('获赞', Formatters.formatCount(likes)),
                if (archiveView != null)
                  _buildStatPill('播放', Formatters.formatCount(archiveView)),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatPill(String label, String value) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          value,
          style: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.bold,
            color: Colors.white,
          ),
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: TextStyle(
            fontSize: 12,
            color: Colors.white.withValues(alpha: 0.5),
          ),
        ),
      ],
    );
  }

  Widget _buildFilterBar(UpSpaceState state) {
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            ...UpVideoOrder.values.map((order) {
              return ChoiceChip(
                label: Text(order.label),
                selected: state.order == order,
                onSelected: (_) =>
                    ref.read(upProvider(widget.mid).notifier).changeOrder(order),
              );
            }),
            SizedBox(
              width: 220,
              height: 36,
              child: TextField(
                controller: _spaceSearchController,
                style: const TextStyle(fontSize: 13),
                decoration: InputDecoration(
                  hintText: '搜索 TA 的投稿...',
                  hintStyle: const TextStyle(fontSize: 12, color: Colors.white38),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 0,
                  ),
                  suffixIcon: IconButton(
                    icon: const Icon(Icons.search, size: 18),
                    onPressed: () => ref
                        .read(upProvider(widget.mid).notifier)
                        .searchVideos(_spaceSearchController.text),
                  ),
                ),
                onSubmitted: (val) =>
                    ref.read(upProvider(widget.mid).notifier).searchVideos(val),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildVideoList(BuildContext context, UpSpaceState state) {
    if (state.isLoadingVideos && state.videos.isEmpty) {
      return const SliverFillRemaining(
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (state.videos.isEmpty) {
      return const SliverFillRemaining(
        child: Center(
          child: Text('暂无匹配的投稿视频', style: TextStyle(color: Colors.white54)),
        ),
      );
    }
    return SliverPadding(
      padding: const EdgeInsets.all(10),
      sliver: SliverGrid(
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 300,
          childAspectRatio: 1.05,
          crossAxisSpacing: 10,
          mainAxisSpacing: 12,
        ),
        delegate: SliverChildBuilderDelegate((context, index) {
          if (index == state.videos.length) {
            return const Center(
              child: CircularProgressIndicator(color: Color(0xFFFB7299)),
            );
          }
          final video = state.videos[index];
          return VideoCard(
            title: video.title,
            cover: video.cover,
            author: video.author,
            viewCount: video.viewCount,
            duration: video.duration,
            date: video.date,
            onTap: () => context.push('/player/${video.bvid}'),
          );
        }, childCount: state.videos.length + (state.hasMore ? 1 : 0)),
      ),
    );
  }
}
