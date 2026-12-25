import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/bili_client.dart';
import '../../core/models.dart';

final libraryServiceProvider = Provider<LibraryService>((ref) {
  return LibraryService(ref.read(biliClientProvider));
});

class HistoryPageResult {
  final List<VideoSummary> items;
  final int max;
  final int viewAt;
  final String business;
  final bool hasMore;

  const HistoryPageResult({
    required this.items,
    required this.max,
    required this.viewAt,
    required this.business,
    required this.hasMore,
  });
}

class LibraryService {
  final BiliClient _client;

  LibraryService(this._client);

  /// 获取稍后再看列表
  Future<List<VideoSummary>> getToViewList() async {
    try {
      final res = await _client.dio.get('/x/v2/history/toview/web');
      if (res.data is Map && res.data['code'] == 0) {
        final list = res.data['data']?['list'] as List<dynamic>? ?? const [];
        return list
            .whereType<Map<String, dynamic>>()
            .map(VideoSummary.fromToViewJson)
            .where((v) => v.bvid.isNotEmpty)
            .toList();
      }
      throw Exception(res.data['message'] ?? '获取稍后再看失败');
    } catch (e) {
      debugPrint('[LibraryService] getToViewList failed: $e');
      rethrow;
    }
  }

  /// 从稍后再看中移除
  Future<void> deleteFromToView(int aid) async {
    final csrf = _client.getCookieValue('bili_jct') ?? '';
    if (csrf.isEmpty) {
      throw Exception('登录凭证缺少 bili_jct');
    }
    final res = await _client.dio.post(
      '/x/v2/history/toview/del',
      data: {'aid': aid.toString(), 'csrf': csrf},
      options: Options(contentType: Headers.formUrlEncodedContentType),
    );
    if (res.data is Map && res.data['code'] != 0) {
      throw Exception(res.data['message'] ?? '移除失败');
    }
  }

  /// 获取观看历史列表（仅保留视频稿件）
  Future<HistoryPageResult> getHistory({
    int max = 0,
    int viewAt = 0,
    String business = '',
  }) async {
    try {
      final res = await _client.dio.get(
        '/x/web-interface/history/cursor',
        queryParameters: {
          'max': max,
          'view_at': viewAt,
          'business': business,
          'type': 'archive',
          'ps': 20,
        },
      );
      if (res.data is Map && res.data['code'] == 0) {
        final data = res.data['data'] as Map<String, dynamic>? ?? const {};
        final cursor = data['cursor'] as Map<String, dynamic>? ?? const {};
        final list = data['list'] as List<dynamic>? ?? const [];
        final items = list
            .whereType<Map<String, dynamic>>()
            .map(VideoSummary.fromHistoryJson)
            .where((v) => v.bvid.isNotEmpty)
            .toList();
        final nextMax = (cursor['max'] as num?)?.toInt() ?? 0;
        final nextViewAt = (cursor['view_at'] as num?)?.toInt() ?? 0;
        final nextBusiness = cursor['business']?.toString() ?? '';
        return HistoryPageResult(
          items: items,
          max: nextMax,
          viewAt: nextViewAt,
          business: nextBusiness,
          hasMore: list.isNotEmpty && nextMax > 0,
        );
      }
      throw Exception(res.data['message'] ?? '获取观看历史失败');
    } catch (e) {
      debugPrint('[LibraryService] getHistory failed: $e');
      rethrow;
    }
  }
}
