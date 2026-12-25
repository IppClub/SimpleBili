import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../shared/image_cache_manager.dart';
import '../../shared/video_card.dart';
import 'favorite_provider.dart';

class FavoritePage extends ConsumerWidget {
  const FavoritePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(favoriteListProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('我的收藏')),
      body: RefreshIndicator(
        onRefresh: () => ref.read(favoriteListProvider.notifier).load(),
        child: _buildBody(context, state),
      ),
    );
  }

  Widget _buildBody(BuildContext context, FavoriteListState state) {
    if (state.isLoading && state.folders.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (state.error != null && state.folders.isEmpty) {
      return Center(child: Text('加载失败: ${state.error}'));
    }
    if (state.folders.isEmpty) {
      return const Center(child: Text('暂无收藏夹'));
    }
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 780),
        child: ListView.builder(
          itemCount: state.folders.length,
          itemBuilder: (context, index) {
            final folder = state.folders[index];
            final mediaCount = folder['media_count'] ?? 0;
            final cover = folder['cover']?.toString() ?? '';
            return ListTile(
              leading: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: cover.isNotEmpty
                    ? CachedImage(
                        url: cover,
                        width: 80,
                        height: 50,
                        thumbWidth: 160,
                        thumbHeight: 100,
                        fit: BoxFit.cover,
                        errorBuilder: (_) => Container(
                          width: 80,
                          height: 50,
                          color: Colors.grey[800],
                          child: const Icon(
                            Icons.folder,
                            color: Colors.white38,
                          ),
                        ),
                      )
                    : Container(
                        width: 80,
                        height: 50,
                        color: Colors.grey[800],
                        child: const Icon(Icons.folder, color: Colors.white38),
                      ),
              ),
              title: Text(folder['title']?.toString() ?? '未命名'),
              subtitle: Text('$mediaCount 个内容'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () {
                final id = folder['id'];
                if (id != null) {
                  context.push('/favorite/$id');
                }
              },
            );
          },
        ),
      ),
    );
  }
}

class FavoriteDetailPage extends ConsumerStatefulWidget {
  final int mediaId;

  const FavoriteDetailPage({super.key, required this.mediaId});

  @override
  ConsumerState<FavoriteDetailPage> createState() => _FavoriteDetailPageState();
}

class _FavoriteDetailPageState extends ConsumerState<FavoriteDetailPage> {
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
      ref.read(favoriteDetailProvider(widget.mediaId).notifier).loadMore();
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(favoriteDetailProvider(widget.mediaId));

    return Scaffold(
      appBar: AppBar(title: Text(state.info?['title']?.toString() ?? '收藏夹')),
      body: RefreshIndicator(
        onRefresh: () =>
            ref.read(favoriteDetailProvider(widget.mediaId).notifier).load(),
        child: _buildBody(state),
      ),
    );
  }

  Widget _buildBody(FavoriteDetailState state) {
    if (state.isLoading && state.videos.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (state.error != null && state.videos.isEmpty) {
      return Center(child: Text('加载失败: ${state.error}'));
    }
    if (state.videos.isEmpty) {
      return const Center(child: Text('收藏夹为空'));
    }

    return GridView.builder(
      controller: _scrollController,
      padding: const EdgeInsets.all(10),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 300,
        childAspectRatio: 1.05,
        crossAxisSpacing: 10,
        mainAxisSpacing: 12,
      ),
      itemCount: state.videos.length + (state.hasMore ? 1 : 0),
      itemBuilder: (context, index) {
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
          onAuthorTap: video.authorMid != null && video.authorMid!.isNotEmpty
              ? () => context.push('/up/${video.authorMid}')
              : null,
          onTap: () {
            if (video.bvid.isNotEmpty) {
              context.push('/player/${video.bvid}');
            }
          },
        );
      },
    );
  }
}
