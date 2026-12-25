import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/bili_client.dart';
import '../../core/models.dart';

final searchServiceProvider = Provider<SearchService>((ref) {
  return SearchService(ref.read(biliClientProvider));
});

enum SearchOrder {
  totalrank('totalrank', '综合排序'),
  click('click', '最多播放'),
  pubdate('pubdate', '最新发布');

  final String apiValue;
  final String label;
  const SearchOrder(this.apiValue, this.label);
}

class SearchResultPage {
  final List<VideoSummary> items;
  final int numPages;

  const SearchResultPage({required this.items, required this.numPages});
}

class SearchService {
  final BiliClient _client;

  SearchService(this._client);

  Future<SearchResultPage> searchVideo(
    String keyword,
    int page, {
    SearchOrder order = SearchOrder.totalrank,
  }) async {
    try {
      final res = await _client.getWithWbi(
        '/x/web-interface/wbi/search/type',
        params: {
          'keyword': keyword,
          'search_type': 'video',
          'order': order.apiValue,
          'page': page.toString(),
        },
      );
      if (res.data is Map && res.data['code'] == 0) {
        final data = res.data['data'] as Map<String, dynamic>? ?? const {};
        final rawList = data['result'] as List<dynamic>? ?? const [];
        final items = rawList
            .whereType<Map<String, dynamic>>()
            .map(VideoSummary.fromSearchJson)
            .where((v) => v.bvid.isNotEmpty)
            .toList();
        return SearchResultPage(
          items: items,
          numPages: (data['numPages'] as num?)?.toInt() ?? 0,
        );
      } else {
        throw Exception(res.data['message'] ?? '搜索失败');
      }
    } catch (e) {
      debugPrint('[SearchService] Search failed: $e');
      rethrow;
    }
  }
}
