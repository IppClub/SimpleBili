import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/models.dart';
import 'stream_selector.dart';
import 'video_service.dart';

class VideoPlayerState {
  final bool isLoading;
  final String? error;
  final Map<String, dynamic>? videoInfo;
  final Map<String, dynamic>? playUrlInfo;
  final double speed;
  final int currentQuality;
  final VideoCodecPreference codecPreference;
  final List<Map<String, dynamic>> availableQualities;
  final bool isFavoriting;
  final int? currentCid;
  final bool isLiked;
  final bool isCoined;
  final bool isFavoured;
  final bool autoPlayNext;
  final List<SubtitleTrack> subtitleTracks;
  final SubtitleTrack? activeSubtitleTrack;
  final List<SubtitleCue> subtitleCues;
  final List<VideoComment> comments;
  final bool commentsLoaded;
  final bool isLoadingComments;

  const VideoPlayerState({
    this.isLoading = false,
    this.error,
    this.videoInfo,
    this.playUrlInfo,
    this.speed = 1.0,
    this.currentQuality = 80,
    this.codecPreference = VideoCodecPreference.auto,
    this.availableQualities = const [
      {'qn': 116, 'desc': '1080P 60FPS', 'meta': ''},
      {'qn': 80, 'desc': '1080P', 'meta': ''},
      {'qn': 64, 'desc': '720P', 'meta': ''},
      {'qn': 32, 'desc': '480P', 'meta': ''},
      {'qn': 16, 'desc': '360P', 'meta': ''},
    ],
    this.isFavoriting = false,
    this.currentCid,
    this.isLiked = false,
    this.isCoined = false,
    this.isFavoured = false,
    this.autoPlayNext = true,
    this.subtitleTracks = const [],
    this.activeSubtitleTrack,
    this.subtitleCues = const [],
    this.comments = const [],
    this.commentsLoaded = false,
    this.isLoadingComments = false,
  });

  List<Map<String, dynamic>> get pages {
    final p = videoInfo?['pages'] as List<dynamic>?;
    return p?.whereType<Map<String, dynamic>>().toList() ?? const [];
  }

  Map<String, dynamic>? get ugcSeason {
    return videoInfo?['ugc_season'] as Map<String, dynamic>?;
  }

  bool get hasMultiPages => pages.length > 1;
  bool get hasUgcSeason => ugcSeason != null;
  int? get aid => (videoInfo?['aid'] as num?)?.toInt();

  VideoPlayerState copyWith({
    bool? isLoading,
    String? error,
    Map<String, dynamic>? videoInfo,
    Map<String, dynamic>? playUrlInfo,
    double? speed,
    int? currentQuality,
    VideoCodecPreference? codecPreference,
    List<Map<String, dynamic>>? availableQualities,
    bool? isFavoriting,
    int? currentCid,
    bool? isLiked,
    bool? isCoined,
    bool? isFavoured,
    bool? autoPlayNext,
    List<SubtitleTrack>? subtitleTracks,
    SubtitleTrack? activeSubtitleTrack,
    bool clearActiveSubtitle = false,
    List<SubtitleCue>? subtitleCues,
    List<VideoComment>? comments,
    bool? commentsLoaded,
    bool? isLoadingComments,
    bool clearError = false,
  }) {
    return VideoPlayerState(
      isLoading: isLoading ?? this.isLoading,
      error: clearError ? null : (error ?? this.error),
      videoInfo: videoInfo ?? this.videoInfo,
      playUrlInfo: playUrlInfo ?? this.playUrlInfo,
      speed: speed ?? this.speed,
      currentQuality: currentQuality ?? this.currentQuality,
      codecPreference: codecPreference ?? this.codecPreference,
      availableQualities: availableQualities ?? this.availableQualities,
      isFavoriting: isFavoriting ?? this.isFavoriting,
      currentCid: currentCid ?? this.currentCid,
      isLiked: isLiked ?? this.isLiked,
      isCoined: isCoined ?? this.isCoined,
      isFavoured: isFavoured ?? this.isFavoured,
      autoPlayNext: autoPlayNext ?? this.autoPlayNext,
      subtitleTracks: subtitleTracks ?? this.subtitleTracks,
      activeSubtitleTrack: clearActiveSubtitle
          ? null
          : (activeSubtitleTrack ?? this.activeSubtitleTrack),
      subtitleCues: subtitleCues ?? this.subtitleCues,
      comments: comments ?? this.comments,
      commentsLoaded: commentsLoaded ?? this.commentsLoaded,
      isLoadingComments: isLoadingComments ?? this.isLoadingComments,
    );
  }
}

class PlayerNotifier extends StateNotifier<VideoPlayerState> {
  final VideoService _service;
  final String _bvid;
  bool _isTogglingLike = false;
  bool _isGivingCoin = false;

  PlayerNotifier(this._service, this._bvid) : super(const VideoPlayerState());

  static bool get _isMobile =>
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;

  Future<void> loadVideo({int? cid}) async {
    if (!mounted) return;
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final info = state.videoInfo ?? await _service.getVideoInfo(_bvid);
      if (!mounted) return;
      final targetCid = cid ?? (info['cid'] as num?)?.toInt();
      if (targetCid == null) {
        throw Exception('无法获取视频 cid');
      }
      final aid = (info['aid'] as num?)?.toInt();

      // 先展示视频标题/简介/选集，不等待 playurl
      state = state.copyWith(videoInfo: info, currentCid: targetCid);

      // 关键路径仅拉取 playurl，让播放器第一时间开播；点赞/投币/收藏态和字幕并行后台补齐
      unawaited(_loadSecondaryMetadata(targetCid: targetCid, aid: aid));

      final playInfo = await _service.getPlayUrl(_bvid, targetCid, qn: 127);
      if (!mounted) return;

      final qualities = StreamSelector.extractQualitiesWithMeta(
        playInfo,
        isMobile: _isMobile,
        codecPreference: state.codecPreference,
      );
      final bestQn = StreamSelector.pickBestDefaultQuality(
        qualities,
        fallback: (playInfo['quality'] as num?)?.toInt() ?? state.currentQuality,
      );

      state = state.copyWith(
        isLoading: false,
        videoInfo: info,
        playUrlInfo: playInfo,
        availableQualities: qualities.isNotEmpty ? qualities : null,
        currentCid: targetCid,
        currentQuality: bestQn,
        clearActiveSubtitle: true,
        subtitleCues: const [],
      );
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  Future<void> _loadSecondaryMetadata({
    required int targetCid,
    required int? aid,
  }) async {
    try {
      final results = await Future.wait([
        _service.hasLiked(_bvid),
        _service.hasCoined(_bvid),
        aid != null ? _service.hasFavoured(aid) : Future.value(false),
        _service.getSubtitleTracks(_bvid, targetCid),
      ]);
      if (!mounted || state.currentCid != targetCid) return;
      state = state.copyWith(
        isLiked: results[0] as bool,
        isCoined: results[1] as bool,
        isFavoured: results[2] as bool,
        subtitleTracks: results[3] as List<SubtitleTrack>,
      );
    } catch (_) {}
  }

  Future<void> switchPage(int cid) async {
    if (state.currentCid == cid || !mounted) return;
    state = state.copyWith(
      isLoading: true,
      clearError: true,
      currentCid: cid,
      clearActiveSubtitle: true,
      subtitleCues: const [],
      subtitleTracks: const [],
    );

    unawaited(_loadSubtitlesOnly(cid));

    try {
      final playInfo = await _service.getPlayUrl(_bvid, cid, qn: 127);
      if (!mounted) return;

      final qualities = StreamSelector.extractQualitiesWithMeta(
        playInfo,
        isMobile: _isMobile,
        codecPreference: state.codecPreference,
      );

      int nextQn = state.currentQuality;
      if (qualities.isNotEmpty && !qualities.any((q) => q['qn'] == nextQn)) {
        nextQn = StreamSelector.pickBestDefaultQuality(
          qualities,
          fallback: state.currentQuality,
        );
      }

      state = state.copyWith(
        isLoading: false,
        playUrlInfo: playInfo,
        currentCid: cid,
        currentQuality: nextQn,
        availableQualities: qualities.isNotEmpty ? qualities : null,
      );
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  Future<void> _loadSubtitlesOnly(int cid) async {
    try {
      final tracks = await _service.getSubtitleTracks(_bvid, cid);
      if (!mounted || state.currentCid != cid) return;
      state = state.copyWith(subtitleTracks: tracks);
    } catch (_) {}
  }

  Future<bool> switchToNextPage() async {
    if (!state.hasMultiPages || state.currentCid == null) return false;
    final pages = state.pages;
    final idx = pages.indexWhere((p) => p['cid'] == state.currentCid);
    if (idx < 0 || idx + 1 >= pages.length) return false;
    final nextCid = (pages[idx + 1]['cid'] as num?)?.toInt();
    if (nextCid == null) return false;
    await switchPage(nextCid);
    return true;
  }

  void setAutoPlayNext(bool enabled) {
    state = state.copyWith(autoPlayNext: enabled);
  }

  void changeCodecPreference(VideoCodecPreference pref) {
    if (state.codecPreference == pref || !mounted) return;
    final playInfo = state.playUrlInfo;
    final updatedQualities = playInfo != null
        ? StreamSelector.extractQualitiesWithMeta(
            playInfo,
            isMobile: _isMobile,
            codecPreference: pref,
          )
        : state.availableQualities;
    state = state.copyWith(
      codecPreference: pref,
      availableQualities: updatedQualities.isNotEmpty
          ? updatedQualities
          : state.availableQualities,
    );
  }

  Future<void> changeQuality(int qn) async {
    if (state.currentQuality == qn || !mounted) return;
    final dashVideos =
        state.playUrlInfo?['dash']?['video'] as List<dynamic>? ?? const [];
    final alreadyHasStream = dashVideos.any(
      (v) => v is Map && (v['id'] as num?)?.toInt() == qn,
    );
    if (alreadyHasStream) {
      state = state.copyWith(currentQuality: qn);
      return;
    }

    final cid = state.currentCid ?? (state.videoInfo?['cid'] as num?)?.toInt();
    if (cid == null) return;

    state = state.copyWith(currentQuality: qn, isLoading: true);
    try {
      final playInfo = await _service.getPlayUrl(_bvid, cid, qn: qn);
      if (!mounted) return;
      final qualities = StreamSelector.extractQualitiesWithMeta(
        playInfo,
        isMobile: _isMobile,
        codecPreference: state.codecPreference,
      );
      state = state.copyWith(
        isLoading: false,
        playUrlInfo: playInfo,
        availableQualities: qualities.isNotEmpty ? qualities : null,
      );
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(isLoading: false, error: '切换清晰度失败: $e');
    }
  }

  void setSpeed(double speed) {
    if (state.speed == speed) return;
    state = state.copyWith(speed: speed);
  }

  Future<bool> toggleLike() async {
    final aid = state.aid;
    if (aid == null || _isTogglingLike) return state.isLiked;
    _isTogglingLike = true;

    final prevLiked = state.isLiked;
    final prevInfo = state.videoInfo;
    final target = !prevLiked;

    state = state.copyWith(
      isLiked: target,
      videoInfo: _adjustStat(prevInfo, 'like', target ? 1 : -1),
    );

    try {
      await _service.likeVideo(aid: aid, like: target);
      return target;
    } catch (e) {
      if (mounted) {
        state = state.copyWith(isLiked: prevLiked, videoInfo: prevInfo);
      }
      rethrow;
    } finally {
      _isTogglingLike = false;
    }
  }

  Future<void> giveCoin() async {
    final aid = state.aid;
    if (aid == null || state.isCoined || _isGivingCoin) return;
    _isGivingCoin = true;

    final prevInfo = state.videoInfo;
    state = state.copyWith(
      isCoined: true,
      videoInfo: _adjustStat(prevInfo, 'coin', 1),
    );
    try {
      await _service.coinVideo(aid: aid, multiply: 1);
    } catch (e) {
      if (mounted) {
        state = state.copyWith(isCoined: false, videoInfo: prevInfo);
      }
      rethrow;
    } finally {
      _isGivingCoin = false;
    }
  }

  Future<void> addToFavorite({
    required int aid,
    required List<int> folderIds,
  }) async {
    if (state.isFavoriting || !mounted) return;
    state = state.copyWith(isFavoriting: true);
    try {
      await _service.addToFavorite(aid: aid, folderIds: folderIds);
      final info = await _service.getVideoInfo(_bvid);
      if (!mounted) return;
      state = state.copyWith(
        videoInfo: info,
        isFavoured: true,
        isFavoriting: false,
      );
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(isFavoriting: false);
      rethrow;
    }
  }

  Future<void> addToView() async {
    await _service.addToView(_bvid);
  }

  Future<void> selectSubtitle(SubtitleTrack? track) async {
    if (track == null) {
      state = state.copyWith(
        clearActiveSubtitle: true,
        subtitleCues: const [],
      );
      return;
    }
    state = state.copyWith(activeSubtitleTrack: track, subtitleCues: const []);
    final cues = await _service.fetchSubtitleCues(track.subtitleUrl);
    if (!mounted) return;
    if (state.activeSubtitleTrack?.lan == track.lan) {
      state = state.copyWith(subtitleCues: cues);
    }
  }

  Future<void> loadComments() async {
    final aid = state.aid;
    if (aid == null || state.isLoadingComments || state.commentsLoaded) return;
    state = state.copyWith(isLoadingComments: true);
    try {
      final comments = await _service.getTopComments(aid);
      if (!mounted) return;
      state = state.copyWith(
        comments: comments,
        commentsLoaded: true,
        isLoadingComments: false,
      );
    } catch (_) {
      if (!mounted) return;
      state = state.copyWith(isLoadingComments: false, commentsLoaded: true);
    }
  }

  Future<void> reportHistory(int progressSeconds) async {
    final aid = state.aid;
    final cid = state.currentCid;
    if (aid == null || cid == null) return;
    await _service.reportHistory(
      aid: aid,
      cid: cid,
      progressSeconds: progressSeconds,
    );
  }

  static Map<String, dynamic>? _adjustStat(
    Map<String, dynamic>? info,
    String field,
    int delta,
  ) {
    if (info == null) return null;
    final stat = Map<String, dynamic>.from(
      info['stat'] as Map<String, dynamic>? ?? const {},
    );
    final current = (stat[field] as num?)?.toInt() ?? 0;
    final next = current + delta;
    stat[field] = next < 0 ? 0 : next;
    return <String, dynamic>{...info, 'stat': stat};
  }
}

final playerProvider =
    StateNotifierProvider.autoDispose.family<
      PlayerNotifier,
      VideoPlayerState,
      String
    >((ref, bvid) {
      return PlayerNotifier(ref.read(videoServiceProvider), bvid)..loadVideo();
    });
