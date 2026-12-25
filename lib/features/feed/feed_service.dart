import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/bili_client.dart';
import '../../core/models.dart';

final feedServiceProvider = Provider<FeedService>((ref) {
  return FeedService(ref.read(biliClientProvider));
});

class FeedPageResult {
  final List<DynamicVideoItem> items;
  final String offset;
  final bool hasMore;

  const FeedPageResult({
    required this.items,
    required this.offset,
    required this.hasMore,
  });
}

class FeedService {
  final BiliClient _client;

  FeedService(this._client);

  Future<FeedPageResult> getVideoFeed({String offset = ''}) async {
    try {
      final res = await _client.dio.get(
        '/x/polymer/web-dynamic/v1/feed/all',
        queryParameters: {
          'type': 'video',
          'offset': offset,
          'timezone_offset': '-480',
        },
      );
      if (res.data is Map && res.data['code'] == 0) {
        final data = res.data['data'] as Map<String, dynamic>? ?? const {};
        final rawItems = data['items'] as List<dynamic>? ?? const [];
        final items = rawItems
            .whereType<Map<String, dynamic>>()
            .map(DynamicVideoItem.fromJson)
            .where((item) => item.bvid.isNotEmpty)
            .toList();
        return FeedPageResult(
          items: items,
          offset: data['offset']?.toString() ?? '',
          hasMore: data['has_more'] == true,
        );
      } else {
        throw Exception(res.data['message'] ?? '获取动态失败');
      }
    } catch (e) {
      debugPrint('[FeedService] Fetch feed failed: $e');
      rethrow;
    }
  }

  Future<List<FollowGroup>> getFollowGroups() async {
    try {
      final res = await _client.dio.get('/x/relation/tags');
      if (res.data is Map && res.data['code'] == 0) {
        final rawList = res.data['data'] as List<dynamic>? ?? const [];
        return rawList
            .whereType<Map<String, dynamic>>()
            .map(FollowGroup.fromJson)
            .where((g) => g.count > 0)
            .toList();
      }
    } catch (e) {
      debugPrint('[FeedService] getFollowGroups failed: $e');
    }
    return const [];
  }

  Future<Set<String>> getGroupMemberMids(int tagId) async {
    final user = await _client.getCurrentUser();
    if (user == null || user.mid <= 0) return const {};

    final mids = <String>{};
    try {
      for (int page = 1; page <= 5; page++) {
        final res = await _client.dio.get(
          '/x/relation/tag',
          queryParameters: {
            'mid': user.mid,
            'tagid': tagId,
            'pn': page,
            'ps': 50,
          },
        );
        if (res.data is Map && res.data['code'] == 0) {
          final list = res.data['data'] as List<dynamic>? ?? const [];
          if (list.isEmpty) break;
          for (final item in list) {
            if (item is Map && item['mid'] != null) {
              mids.add(item['mid'].toString());
            }
          }
          if (list.length < 50) break;
        } else {
          break;
        }
      }
    } catch (e) {
      debugPrint('[FeedService] getGroupMemberMids failed: $e');
    }
    return mids;
  }

  /// 视频点赞 / 取消点赞（直接调用 B 站 /x/web-interface/archive/like）
  Future<void> toggleDynamicLike({
    required DynamicVideoItem item,
    required bool like,
  }) async {
    final csrf = _client.getCookieValue('bili_jct') ?? '';
    if (csrf.isEmpty) {
      throw Exception('登录凭证缺少 bili_jct');
    }

    final res = await _client.dio.post(
      '/x/web-interface/archive/like',
      data: {
        if (item.aid != null) 'aid': item.aid.toString() else 'bvid': item.bvid,
        'like': like ? '1' : '2',
        'csrf': csrf,
      },
      options: Options(contentType: Headers.formUrlEncodedContentType),
    );
    if (res.data is Map) {
      final code = res.data['code'];
      // 0=成功；65006=已赞过（点赞场景视为成功）；65004=未点赞（取消场景视为成功）
      if (code == 0 || (like && code == 65006) || (!like && code == 65004)) {
        return;
      }
      throw Exception(res.data['message'] ?? (like ? '点赞失败' : '取消点赞失败'));
    }
  }

  Future<void> addToView(String bvid) async {
    final csrf = _client.getCookieValue('bili_jct') ?? '';
    if (csrf.isEmpty) {
      throw Exception('登录凭证缺少 bili_jct');
    }
    final res = await _client.dio.post(
      '/x/v2/history/toview/add',
      data: {'bvid': bvid, 'csrf': csrf},
      options: Options(contentType: Headers.formUrlEncodedContentType),
    );
    if (res.data is Map && res.data['code'] != 0) {
      throw Exception(res.data['message'] ?? '加入稍后再看失败');
    }
  }
}
