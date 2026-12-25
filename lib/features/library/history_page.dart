import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../shared/video_card.dart';
import 'library_provider.dart';

class HistoryPage extends ConsumerStatefulWidget {
  const HistoryPage({super.key});

  @override
  ConsumerState<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends ConsumerState<HistoryPage> {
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
      ref.read(historyProvider.notifier).loadMore();
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(historyProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('观看历史')),
      body: RefreshIndicator(
        onRefresh: () => ref.read(historyProvider.notifier).load(),
        child: _buildBody(state),
      ),
    );
  }

  Widget _buildBody(HistoryState state) {
    if (state.isLoading && state.items.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (state.error != null && state.items.isEmpty) {
      return Center(child: Text('加载失败: ${state.error}'));
    }
    if (state.items.isEmpty) {
      return const Center(
        child: Text('暂无观看历史', style: TextStyle(color: Colors.white54)),
      );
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
      itemCount: state.items.length + (state.hasMore ? 1 : 0),
      itemBuilder: (context, index) {
        if (index == state.items.length) {
          return const Center(
            child: CircularProgressIndicator(color: Color(0xFFFB7299)),
          );
        }
        final video = state.items[index];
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
          onTap: () => context.push('/player/${video.bvid}'),
        );
      },
    );
  }
}
