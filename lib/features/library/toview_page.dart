import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../shared/video_card.dart';
import 'library_provider.dart';

class ToViewPage extends ConsumerWidget {
  const ToViewPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(toViewProvider);

    return Scaffold(
      appBar: AppBar(title: Text('稍后再看 (${state.items.length})')),
      body: RefreshIndicator(
        onRefresh: () => ref.read(toViewProvider.notifier).load(),
        child: _buildBody(context, ref, state),
      ),
    );
  }

  Widget _buildBody(BuildContext context, WidgetRef ref, ToViewState state) {
    if (state.isLoading && state.items.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (state.error != null && state.items.isEmpty) {
      return Center(child: Text('加载失败: ${state.error}'));
    }
    if (state.items.isEmpty) {
      return const Center(
        child: Text('稍后再看列表为空', style: TextStyle(color: Colors.white54)),
      );
    }

    return GridView.builder(
      padding: const EdgeInsets.all(10),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 300,
        childAspectRatio: 1.05,
        crossAxisSpacing: 10,
        mainAxisSpacing: 12,
      ),
      itemCount: state.items.length,
      itemBuilder: (context, index) {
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
          trailingAction: video.aid != null
              ? Material(
                  color: Colors.black.withValues(alpha: 0.65),
                  borderRadius: BorderRadius.circular(14),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () async {
                      try {
                        await ref.read(toViewProvider.notifier).remove(video);
                      } catch (e) {
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(
                          context,
                        ).showSnackBar(SnackBar(content: Text('移除失败: $e')));
                      }
                    },
                    child: const Padding(
                      padding: EdgeInsets.all(4),
                      child: Icon(Icons.close, size: 15, color: Colors.white),
                    ),
                  ),
                )
              : null,
        );
      },
    );
  }
}
