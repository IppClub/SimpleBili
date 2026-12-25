import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/bili_client.dart';
import '../../core/models.dart';

final videoServiceProvider = Provider<VideoService>((ref) {
  return VideoService(ref.read(biliClientProvider));
});

class VideoService {
  final BiliClient _client;

  VideoService(this._client);

  Future<Map<String, dynamic>> getVideoInfo(String bvid) async {
    try {
      final res = await _client.dio.get(
        '/x/web-interface/view',
        queryParameters: {'bvid': bvid},
      );
      if (res.data is Map && res.data['code'] == 0) {
        return res.data['data'] as Map<String, dynamic>;
      }
      throw Exception(res.data['message'] ?? '获取视频信息失败');
    } catch (e) {
      debugPrint('[VideoService] Get video info failed: $e');
      rethrow;
    }
  }

  /// 默认请求最高画质 qn=127 + fnval=4048（DASH 响应会一次返回全部可用清晰度流）
  Future<Map<String, dynamic>> getPlayUrl(
    String bvid,
    int cid, {
    int qn = 127,
  }) async {
    final Map<String, dynamic> params = {
      'bvid': bvid,
      'cid': cid.toString(),
      'qn': qn.toString(),
      'fnval': '4048',
      'fnver': '0',
      'fourk': '1',
    };

    try {
      final res = await _client.getWithWbi(
        '/x/player/wbi/playurl',
        params: params,
      );
      if (res.data is Map && res.data['code'] == 0) {
        return res.data['data'] as Map<String, dynamic>;
      }
      throw Exception(res.data['message'] ?? '获取播放地址失败');
    } catch (e) {
      debugPrint('[VideoService] Get play URL failed: $e');
      rethrow;
    }
  }

  Future<int?> getCurrentUserMid() async {
    final user = await _client.getCurrentUser();
    return user != null && user.mid > 0 ? user.mid : null;
  }

  Future<List<Map<String, dynamic>>> getFavoriteFolders(int mid) async {
    try {
      final res = await _client.dio.get(
        '/x/v3/fav/folder/created/list-all',
        queryParameters: {'up_mid': mid.toString(), 'type': '2'},
      );
      if (res.data is Map && res.data['code'] == 0) {
        final data = res.data['data'] ?? {};
        final list = data['list'] as List<dynamic>? ?? const [];
        return list.whereType<Map<String, dynamic>>().toList();
      }
    } catch (e) {
      debugPrint('[VideoService] Get favorite folders failed: $e');
    }
    return const [];
  }

  Future<void> addToFavorite({
    required int aid,
    required List<int> folderIds,
  }) async {
    final csrf = _client.getCookieValue('bili_jct');
    if (csrf == null || csrf.isEmpty) {
      throw Exception('登录凭证缺少 bili_jct');
    }
    if (folderIds.isEmpty) return;

    final res = await _client.dio.post(
      '/x/v3/fav/resource/deal',
      data: {
        'rid': aid.toString(),
        'type': '2',
        'add_media_ids': folderIds.join(','),
        'del_media_ids': '',
        'csrf': csrf,
      },
      options: Options(contentType: Headers.formUrlEncodedContentType),
    );
    if (res.data is Map && res.data['code'] != 0) {
      throw Exception(res.data['message'] ?? '收藏失败');
    }
  }

  Future<bool> hasLiked(String bvid) async {
    try {
      final res = await _client.dio.get(
        '/x/web-interface/archive/has/like',
        queryParameters: {'bvid': bvid},
      );
      if (res.data is Map && res.data['code'] == 0) {
        return res.data['data'] == 1;
      }
    } catch (_) {}
    return false;
  }

  Future<void> likeVideo({required int aid, required bool like}) async {
    final csrf = _client.getCookieValue('bili_jct') ?? '';
    if (csrf.isEmpty) throw Exception('登录凭证缺少 bili_jct');
    final res = await _client.dio.post(
      '/x/web-interface/archive/like',
      data: {
        'aid': aid.toString(),
        'like': like ? '1' : '2',
        'csrf': csrf,
      },
      options: Options(contentType: Headers.formUrlEncodedContentType),
    );
    if (res.data is Map) {
      final code = res.data['code'];
      if (code == 0 || (like && code == 65006) || (!like && code == 65004)) {
        return;
      }
      throw Exception(res.data['message'] ?? (like ? '点赞失败' : '取消点赞失败'));
    }
  }

  Future<bool> hasCoined(String bvid) async {
    try {
      final res = await _client.dio.get(
        '/x/web-interface/archive/coins',
        queryParameters: {'bvid': bvid},
      );
      if (res.data is Map && res.data['code'] == 0) {
        final multiply = (res.data['data']?['multiply'] as num?)?.toInt() ?? 0;
        return multiply > 0;
      }
    } catch (_) {}
    return false;
  }

  Future<void> coinVideo({required int aid, int multiply = 1}) async {
    final csrf = _client.getCookieValue('bili_jct') ?? '';
    if (csrf.isEmpty) throw Exception('登录凭证缺少 bili_jct');
    final res = await _client.dio.post(
      '/x/web-interface/coin/add',
      data: {
        'aid': aid.toString(),
        'multiply': multiply.toString(),
        'select_like': '1',
        'csrf': csrf,
      },
      options: Options(contentType: Headers.formUrlEncodedContentType),
    );
    if (res.data is Map && res.data['code'] != 0) {
      throw Exception(res.data['message'] ?? '投币失败');
    }
  }

  Future<bool> hasFavoured(int aid) async {
    try {
      final res = await _client.dio.get(
        '/x/v2/fav/video/favoured',
        queryParameters: {'aid': aid.toString()},
      );
      if (res.data is Map && res.data['code'] == 0) {
        return res.data['data']?['favoured'] == true;
      }
    } catch (_) {}
    return false;
  }

  Future<void> addToView(String bvid) async {
    final csrf = _client.getCookieValue('bili_jct') ?? '';
    if (csrf.isEmpty) throw Exception('登录凭证缺少 bili_jct');
    final res = await _client.dio.post(
      '/x/v2/history/toview/add',
      data: {'bvid': bvid, 'csrf': csrf},
      options: Options(contentType: Headers.formUrlEncodedContentType),
    );
    if (res.data is Map && res.data['code'] != 0) {
      throw Exception(res.data['message'] ?? '加入稍后再看失败');
    }
  }

  /// 上报观看进度至 B 站历史记录
  Future<void> reportHistory({
    required int aid,
    required int cid,
    required int progressSeconds,
  }) async {
    final csrf = _client.getCookieValue('bili_jct') ?? '';
    if (csrf.isEmpty || aid <= 0 || cid <= 0) return;
    try {
      await _client.dio.post(
        '/x/v2/history/report',
        data: {
          'aid': aid.toString(),
          'cid': cid.toString(),
          'progress': progressSeconds.toString(),
          'platform': 'web',
          'csrf': csrf,
        },
        options: Options(contentType: Headers.formUrlEncodedContentType),
      );
    } catch (e) {
      debugPrint('[VideoService] reportHistory warning: $e');
    }
  }

  /// 获取视频 CC / AI 字幕轨道列表
  Future<List<SubtitleTrack>> getSubtitleTracks(String bvid, int cid) async {
    try {
      final res = await _client.getWithWbi(
        '/x/player/wbi/v2',
        params: {'bvid': bvid, 'cid': cid.toString()},
      );
      if (res.data is Map && res.data['code'] == 0) {
        final rawList =
            res.data['data']?['subtitle']?['subtitles'] as List<dynamic>? ??
            const [];
        return rawList
            .whereType<Map<String, dynamic>>()
            .map(SubtitleTrack.fromJson)
            .where((t) => t.subtitleUrl.isNotEmpty)
            .toList();
      }
    } catch (e) {
      debugPrint('[VideoService] getSubtitleTracks failed: $e');
    }
    return const [];
  }

  /// 拉取单条字幕轨道内容
  Future<List<SubtitleCue>> fetchSubtitleCues(String subtitleUrl) async {
    try {
      final res = await _client.dio.get(subtitleUrl);
      if (res.data is Map) {
        final body = res.data['body'] as List<dynamic>? ?? const [];
        return body
            .whereType<Map<String, dynamic>>()
            .map(SubtitleCue.fromJson)
            .where((c) => c.content.isNotEmpty)
            .toList();
      }
    } catch (e) {
      debugPrint('[VideoService] fetchSubtitleCues failed: $e');
    }
    return const [];
  }

  /// 懒加载只读热门与置顶评论（不主动打扰）
  Future<List<VideoComment>> getTopComments(int aid) async {
    try {
      final res = await _client.dio.get(
        '/x/v2/reply',
        queryParameters: {'type': '1', 'oid': aid.toString(), 'sort': '2', 'ps': '20'},
      );
      if (res.data is Map && res.data['code'] == 0) {
        final data = res.data['data'] as Map<String, dynamic>? ?? const {};
        final comments = <VideoComment>[];
        final upperTop = data['upper']?['top'];
        if (upperTop is Map<String, dynamic>) {
          comments.add(VideoComment.fromJson(upperTop, isPinned: true));
        }
        final replies = data['replies'] as List<dynamic>? ?? const [];
        for (final item in replies) {
          if (item is Map<String, dynamic>) {
            final comment = VideoComment.fromJson(item);
            if (!comments.any((c) => c.rpid == comment.rpid)) {
              comments.add(comment);
            }
          }
        }
        return comments;
      }
    } catch (e) {
      debugPrint('[VideoService] getTopComments failed: $e');
    }
    return const [];
  }
}
