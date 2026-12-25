import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/bili_client.dart';
import '../../core/models.dart';

final favoriteServiceProvider = Provider<FavoriteService>((ref) {
  return FavoriteService(ref.read(biliClientProvider));
});

class FavoriteDetailResult {
  final List<VideoSummary> videos;
  final Map<String, dynamic>? info;
  final bool hasMore;

  const FavoriteDetailResult({
    required this.videos,
    this.info,
    required this.hasMore,
  });
}

class FavoriteService {
  final BiliClient _client;

  FavoriteService(this._client);

  /// 获取用户创建的收藏夹列表（复用缓存的 CurrentUser.mid）
  Future<List<Map<String, dynamic>>> getFavoriteList() async {
    final user = await _client.getCurrentUser();
    if (user == null || user.mid <= 0) {
      throw Exception('未获取到当前用户信息，请重新登录');
    }

    final res = await _client.dio.get(
      '/x/v3/fav/folder/created/list-all',
      queryParameters: {'up_mid': user.mid, 'jsonp': 'jsonp'},
    );
    if (res.data is Map && res.data['code'] == 0) {
      final list = res.data['data']?['list'] as List<dynamic>? ?? const [];
      return list.whereType<Map<String, dynamic>>().toList();
    } else {
      throw Exception(res.data['message'] ?? '获取收藏夹失败');
    }
  }

  /// 获取收藏夹内的视频列表
  Future<FavoriteDetailResult> getFavoriteVideos(
    int mediaId, {
    int page = 1,
    int pageSize = 20,
  }) async {
    final res = await _client.dio.get(
      '/x/v3/fav/resource/list',
      queryParameters: {
        'media_id': mediaId,
        'pn': page,
        'ps': pageSize,
        'platform': 'web',
      },
    );
    if (res.data is Map && res.data['code'] == 0) {
      final data = res.data['data'] as Map<String, dynamic>? ?? const {};
      final medias = data['medias'] as List<dynamic>? ?? const [];
      final videos = medias
          .whereType<Map<String, dynamic>>()
          .map(VideoSummary.fromFavoriteJson)
          .where((v) => v.bvid.isNotEmpty)
          .toList();
      return FavoriteDetailResult(
        videos: videos,
        info: data['info'] as Map<String, dynamic>?,
        hasMore: data['has_more'] == true,
      );
    } else {
      throw Exception(res.data['message'] ?? '获取收藏夹视频失败');
    }
  }
}
