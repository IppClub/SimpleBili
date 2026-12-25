import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/bili_client.dart';
import '../../core/models.dart';

final upServiceProvider = Provider<UpService>((ref) {
  return UpService(ref.read(biliClientProvider));
});

enum UpVideoOrder {
  pubdate('pubdate', '最新发布'),
  click('click', '最多播放'),
  stow('stow', '最多收藏');

  final String apiValue;
  final String label;
  const UpVideoOrder(this.apiValue, this.label);
}

class UpService {
  final BiliClient _client;

  UpService(this._client);

  Future<Map<String, dynamic>> getUpInfo(String mid) async {
    try {
      final res = await _client.getWithWbi(
        '/x/space/wbi/acc/info',
        params: {'mid': mid},
      );
      if (res.data is Map && res.data['code'] == 0) {
        return res.data['data'] as Map<String, dynamic>? ?? const {};
      }
      throw Exception(res.data['message'] ?? '获取 UP 主信息失败');
    } catch (e) {
      debugPrint('[UpService] Get UP info failed: $e');
      rethrow;
    }
  }

  Future<Map<String, dynamic>> getUpStat(String mid) async {
    try {
      final res = await _client.dio.get(
        '/x/space/upstat',
        queryParameters: {'mid': mid},
      );
      if (res.data is Map && res.data['code'] == 0) {
        return res.data['data'] as Map<String, dynamic>? ?? const {};
      }
    } catch (e) {
      debugPrint('[UpService] Get UP stat failed: $e');
    }
    return const {};
  }

  Future<Map<String, dynamic>> getRelationStat(String mid) async {
    try {
      final res = await _client.dio.get(
        '/x/relation/stat',
        queryParameters: {'vmid': mid},
      );
      if (res.data is Map && res.data['code'] == 0) {
        return res.data['data'] as Map<String, dynamic>? ?? const {};
      }
    } catch (e) {
      debugPrint('[UpService] Get relation stat failed: $e');
    }
    return const {};
  }

  Future<bool> isFollowing(String mid) async {
    try {
      final res = await _client.dio.get(
        '/x/relation',
        queryParameters: {'fid': mid},
      );
      if (res.data is Map && res.data['code'] == 0) {
        final attr = (res.data['data']?['attribute'] as num?)?.toInt() ?? 0;
        // 2=已关注, 6=互相关注
        return attr == 2 || attr == 6;
      }
    } catch (e) {
      debugPrint('[UpService] Check relation failed: $e');
    }
    return false;
  }

  Future<void> modifyFollow(String mid, {required bool follow}) async {
    final csrf = _client.getCookieValue('bili_jct') ?? '';
    if (csrf.isEmpty) {
      throw Exception('登录凭证缺少 bili_jct');
    }
    final res = await _client.dio.post(
      '/x/relation/modify',
      data: {
        'fid': mid,
        'act': follow ? '1' : '2',
        're_src': '11',
        'csrf': csrf,
      },
      options: Options(contentType: Headers.formUrlEncodedContentType),
    );
    if (res.data is Map && res.data['code'] != 0) {
      throw Exception(res.data['message'] ?? (follow ? '关注失败' : '取消关注失败'));
    }
  }

  Future<List<VideoSummary>> getUpVideos(
    String mid, {
    required String authorName,
    int page = 1,
    int pageSize = 30,
    UpVideoOrder order = UpVideoOrder.pubdate,
    String keyword = '',
  }) async {
    final params = <String, dynamic>{
      'mid': mid,
      'pn': page.toString(),
      'ps': pageSize.toString(),
      'order': order.apiValue,
    };
    if (keyword.trim().isNotEmpty) {
      params['keyword'] = keyword.trim();
    }

    try {
      final res = await _client.getWithWbi(
        '/x/space/wbi/arc/search',
        params: params,
      );
      if (res.data is Map && res.data['code'] == 0) {
        final vlist =
            res.data['data']?['list']?['vlist'] as List<dynamic>? ?? const [];
        return vlist
            .whereType<Map<String, dynamic>>()
            .map(
              (item) => VideoSummary.fromUpVideoJson(
                item,
                authorName: authorName,
                authorMid: mid,
              ),
            )
            .where((v) => v.bvid.isNotEmpty)
            .toList();
      }
      throw Exception(res.data['message'] ?? '获取 UP 主投稿失败');
    } catch (e) {
      debugPrint('[UpService] Get UP videos failed: $e');
      rethrow;
    }
  }
}
