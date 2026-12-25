import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/formatters.dart';
import '../../shared/video_card.dart';
import 'search_provider.dart';

class SearchPage extends ConsumerStatefulWidget {
  const SearchPage({super.key});

  @override
  ConsumerState<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends ConsumerState<SearchPage> {
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  String? _detectedBvid;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    _searchController.addListener(_onInputChanged);
  }

  @override
  void dispose() {
    _searchController.removeListener(_onInputChanged);
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _onInputChanged() {
    final bvid = Formatters.extractBvid(_searchController.text);
    if (bvid != _detectedBvid) {
      setState(() => _detectedBvid = bvid);
    }
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    if (_scrollController.position.pixels >=
        _scrollController.position.maxScrollExtent - 200) {
      ref.read(searchProvider.notifier).loadMore();
    }
  }

  void _performSearch() {
    final text = _searchController.text.trim();
    if (text.isEmpty) return;

    final bvid = Formatters.extractBvid(text);
    if (bvid != null &&
        (text == bvid ||
            text.contains('bilibili.com') ||
            text.contains('b23.tv'))) {
      FocusScope.of(context).unfocus();
      context.push('/player/$bvid');
      return;
    }

    ref.read(searchProvider.notifier).search(text);
    FocusScope.of(context).unfocus();
  }

  @override
  Widget build(BuildContext context) {
    final searchState = ref.watch(searchProvider);

    return Scaffold(
      appBar: AppBar(
        title: TextField(
          controller: _searchController,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: '搜索视频，或粘贴 BV 号 / B 站链接...',
            border: InputBorder.none,
            filled: false,
            hintStyle: TextStyle(color: Colors.white54),
          ),
          style: const TextStyle(color: Colors.white),
          textInputAction: TextInputAction.search,
          onSubmitted: (_) => _performSearch(),
        ),
        actions: [
          if (_searchController.text.isNotEmpty)
            IconButton(
              icon: const Icon(Icons.clear),
              tooltip: '清空',
              onPressed: () {
                _searchController.clear();
              },
            ),
          IconButton(
            icon: const Icon(Icons.search),
            tooltip: '搜索',
            onPressed: _performSearch,
          ),
        ],
      ),
      body: Column(
        children: [
          if (_detectedBvid != null)
            Material(
              color: const Color(0xFF1B1C20),
              child: ListTile(
                leading: const Icon(
                  Icons.play_circle_fill,
                  color: Color(0xFFFB7299),
                ),
                title: Text('直达视频 $_detectedBvid'),
                subtitle: const Text(
                  '点击立即打开播放页',
                  style: TextStyle(fontSize: 12, color: Colors.white54),
                ),
                trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                onTap: () => context.push('/player/$_detectedBvid'),
              ),
            ),
          Expanded(child: _buildBody(searchState)),
        ],
      ),
    );
  }

  Widget _buildBody(SearchState state) {
    if (state.isLoading && state.items.isEmpty) {
      return const Center(
        child: CircularProgressIndicator(color: Color(0xFFFB7299)),
      );
    }

    if (state.error != null && state.items.isEmpty) {
      return Center(child: Text('搜索失败: ${state.error}'));
    }

    if (!state.isLoading && state.items.isEmpty && state.keyword.isNotEmpty) {
      return const Center(child: Text('未找到相关视频'));
    }

    if (state.items.isEmpty) {
      return const Center(
        child: Text(
          '输入关键词搜索，或直接粘贴 BV 号 / 视频链接直达',
          style: TextStyle(color: Colors.white54),
        ),
      );
    }

    return GridView.builder(
      controller: _scrollController,
      padding: const EdgeInsets.all(12),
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
          title: video.title.isEmpty ? '无标题' : video.title,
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
