import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import '../../core/desktop_window.dart';
import '../../core/formatters.dart';
import '../../core/router.dart';
import '../../core/watch_progress_store.dart';
import 'player_provider.dart';
import 'stream_selector.dart';
import 'video_service.dart';
import 'widgets/episode_section.dart';
import 'widgets/player_controls.dart';
import 'widgets/subtitle_overlay.dart';
import 'widgets/video_info_section.dart';

class PlayerPage extends ConsumerStatefulWidget {
  final String bvid;

  const PlayerPage({super.key, required this.bvid});

  @override
  ConsumerState<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends ConsumerState<PlayerPage> with RouteAware {
  static Player? _activePlayer;

  late final Player player;
  late final VideoController controller;
  PageRoute<dynamic>? _subscribedRoute;
  bool _isPageVisible = true;

  StreamSubscription<PlayerLog>? _logSub;
  StreamSubscription<String>? _errorSub;
  StreamSubscription<bool>? _completedSub;
  Timer? _fullscreenHideTimer;
  Timer? _progressTimer;

  String? _currentUrl;
  int? _currentQuality;
  VideoCodecPreference? _currentCodecPref;
  int? _currentCid;
  String? _currentAudioLabel;
  int _openGeneration = 0;
  Future<void>? _playerConfigFuture;

  double _lastSpeed = 1.0;
  DateTime? _rightKeyDownTime;
  DateTime? _leftKeyDownTime;
  bool _isFullscreen = false;
  bool _isAlwaysOnTop = false;
  bool _fullscreenControlsVisible = true;

  bool get _isMobile =>
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;

  @override
  void initState() {
    super.initState();
    // 延迟按需加载 libmpv，避免冷启动首屏阻塞
    MediaKit.ensureInitialized();
    player = Player(
      configuration: const PlayerConfiguration(
        bufferSize: 32 * 1024 * 1024,
        logLevel: MPVLogLevel.warn,
      ),
    );

    controller = VideoController(player);

    if (player.platform is NativePlayer) {
      final nativePlayer = player.platform as NativePlayer;
      _playerConfigFuture = _configureNativePlayer(nativePlayer);
    }

    _logSub = player.stream.log.listen((log) {
      debugPrint('[mpv ${log.level}] ${log.prefix}: ${log.text}');
    });
    _errorSub = player.stream.error.listen((error) {
      debugPrint('[SimpleBili] Player error: $error');
    });
    _completedSub = player.stream.completed.listen(_onPlaybackCompleted);

    _progressTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      _saveAndReportProgress();
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final current = ref.read(playerProvider(widget.bvid));
      if (current.playUrlInfo != null && _currentUrl == null) {
        _playVideo(current);
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route is PageRoute<dynamic> && route != _subscribedRoute) {
      if (_subscribedRoute != null) {
        appRouteObserver.unsubscribe(this);
      }
      _subscribedRoute = route;
      appRouteObserver.subscribe(this, route);
    }
  }

  @override
  void didPushNext() {
    // 离开当前视频页（例如跳往 UP 主主页或新视频页）时立即暂停播放并取消尚未完成的加载
    _isPageVisible = false;
    _openGeneration++;
    player.pause();
    _saveAndReportProgress(reportRemote: true);
  }

  @override
  void didPopNext() {
    _isPageVisible = true;
  }

  @override
  void dispose() {
    if (_subscribedRoute != null) {
      appRouteObserver.unsubscribe(this);
      _subscribedRoute = null;
    }
    if (_activePlayer == player) {
      _activePlayer = null;
    }
    _progressTimer?.cancel();
    _fullscreenHideTimer?.cancel();
    _saveAndReportProgress(reportRemote: true);
    if (_isFullscreen && DesktopWindow.isWindows) {
      DesktopWindow.setFullscreen(false);
    }
    if (_isAlwaysOnTop && DesktopWindow.isWindows) {
      DesktopWindow.setAlwaysOnTop(false);
    }
    _logSub?.cancel();
    _errorSub?.cancel();
    _completedSub?.cancel();
    player.dispose();
    super.dispose();
  }

  Future<void> _onPlaybackCompleted(bool completed) async {
    if (!completed || !mounted) return;
    await _saveAndReportProgress(reportRemote: true);
    if (!mounted) return;
    final state = ref.read(playerProvider(widget.bvid));
    if (state.autoPlayNext && state.hasMultiPages) {
      final switched = await ref
          .read(playerProvider(widget.bvid).notifier)
          .switchToNextPage();
      if (switched && mounted) {
        _toast('正在自动连播下一 P');
      }
    }
  }

  Future<void> _saveAndReportProgress({bool reportRemote = false}) async {
    final cid = _currentCid;
    if (cid == null) return;
    final posSec = player.state.position.inSeconds;
    final durSec = player.state.duration.inSeconds;
    if (durSec <= 0) return;

    await WatchProgressStore.saveProgressSeconds(
      bvid: widget.bvid,
      cid: cid,
      positionSeconds: posSec,
      durationSeconds: durSec,
    );
    if (reportRemote && posSec > 3 && mounted) {
      await ref.read(playerProvider(widget.bvid).notifier).reportHistory(posSec);
    }
  }

  void _startFullscreenHideTimer() {
    _fullscreenHideTimer?.cancel();
    _fullscreenHideTimer = Timer(const Duration(seconds: 4), () {
      if (mounted && _isFullscreen) {
        setState(() => _fullscreenControlsVisible = false);
      }
    });
  }

  void _onFullscreenInteraction() {
    if (!_fullscreenControlsVisible) {
      setState(() => _fullscreenControlsVisible = true);
    }
    _startFullscreenHideTimer();
  }

  void _toast(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text), duration: const Duration(seconds: 2)),
    );
  }

  Future<void> _playVideo(
    VideoPlayerState playerState, {
    bool preservePosition = false,
  }) async {
    final playUrlInfo = playerState.playUrlInfo;
    if (playUrlInfo == null) return;

    final currentQn = playerState.currentQuality;
    final currentCid = playerState.currentCid;
    final codecPref = playerState.codecPreference;

    final bool cidChanged = currentCid != null && currentCid != _currentCid;
    if (cidChanged) {
      await _saveAndReportProgress(reportRemote: true);
      _currentUrl = null;
      _currentCid = currentCid;
    }

    final selectedVideo = StreamSelector.selectVideoStream(
      playUrlInfo,
      targetQn: currentQn,
      isMobile: _isMobile,
      codecPreference: codecPref,
    );
    final selectedAudio = StreamSelector.selectAudioStream(playUrlInfo);
    final videoUrl = selectedVideo?.url;
    final audioUrl = selectedAudio?.url;
    _currentAudioLabel = selectedAudio?.label;

    if (videoUrl == null ||
        (videoUrl == _currentUrl &&
            currentQn == _currentQuality &&
            codecPref == _currentCodecPref)) {
      return;
    }

    Future<Duration?> resumeFuture;
    if (preservePosition && !cidChanged) {
      final pos = player.state.position;
      resumeFuture = Future.value(
        pos > const Duration(seconds: 1) ? pos : null,
      );
    } else if (currentCid != null) {
      resumeFuture = WatchProgressStore.getProgressSeconds(
        widget.bvid,
        currentCid,
      ).then((sec) => (sec != null && sec > 3) ? Duration(seconds: sec) : null);
    } else {
      resumeFuture = Future.value(null);
    }

    if (!_isPageVisible) return;

    final int myGen = ++_openGeneration;
    _currentUrl = videoUrl;
    _currentQuality = currentQn;
    _currentCodecPref = codecPref;

    // 全局唯一活跃播放器互斥，防止任何路径下出现双视频重音
    if (_activePlayer != null && _activePlayer != player) {
      await _activePlayer!.pause();
    }
    _activePlayer = player;

    final headers = {
      'User-Agent':
          'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/123.0.0.0 Safari/537.36',
      'Referer': 'https://www.bilibili.com',
    };

    debugPrint(
      '[SimpleBili] Video: ${selectedVideo?.summaryText} | Audio: $_currentAudioLabel',
    );
    debugPrint('[SimpleBili] videoUrl: ${Formatters.safePreview(videoUrl)}');
    debugPrint('[SimpleBili] audioUrl: ${Formatters.safePreview(audioUrl)}');

    if (player.platform is NativePlayer) {
      await _playerConfigFuture;
      if (!mounted || myGen != _openGeneration || !_isPageVisible) return;
      final nativePlayer = player.platform as NativePlayer;
      await _applyMpvHeaders(nativePlayer);
      // 统一用 change-list 预绑定外挂音轨（安全支持含 : / ; 的 URL，Android/Windows 均从第 0 帧原生同步）
      await nativePlayer.command(['change-list', 'audio-files', 'clr', '']);
      if (audioUrl != null && audioUrl.isNotEmpty) {
        await nativePlayer.command([
          'change-list',
          'audio-files',
          'append',
          audioUrl,
        ]);
      }
    }

    final resumePosition = await resumeFuture;
    if (!mounted || myGen != _openGeneration || !_isPageVisible) return;

    // 有续播位置时先暂停态打开，seek 到目标位置后再统一开播，彻底避免播几秒后跳回或追帧
    await player.open(
      Media(videoUrl, httpHeaders: headers),
      play: resumePosition == null,
    );

    if (!mounted || myGen != _openGeneration || !_isPageVisible) return;

    if (resumePosition != null) {
      if (player.state.duration <= Duration.zero) {
        await player.stream.duration
            .firstWhere((d) => d > Duration.zero)
            .timeout(const Duration(seconds: 5), onTimeout: () => Duration.zero);
      }
      if (!mounted || myGen != _openGeneration || !_isPageVisible) return;
      await player.seek(resumePosition);
      await player.play();
    }

    if (resumePosition != null && !preservePosition && mounted) {
      _toast('已自动续播至 ${Formatters.formatDuration(resumePosition)}');
    }

    if (playerState.speed != player.state.rate) {
      await player.setRate(playerState.speed);
    }
  }

  Future<void> _configureNativePlayer(NativePlayer nativePlayer) async {
    // B 站视频 CDN 直连（忽略环境变量代理）+ 流层自动重连
    await nativePlayer.setProperty('http-proxy', '');
    await nativePlayer.setProperty(
      'stream-lavf-o',
      'reconnect=1,reconnect_streamed=1,reconnect_delay_max=3',
    );
    await nativePlayer.setProperty('network-timeout', '15');
    await _applyMpvHeaders(nativePlayer);

    if (_isMobile) {
      // 移动端：关闭 demuxer-seekable-cache，防止 Android Surface 挂载时 vo=gpu 触发的
      // refresh seek 与 widListener 的 in-cache seek 竞态把已缓存区间与字节 0 拼接，导致播到第 10s 回跳首帧
      await nativePlayer.setProperty('demuxer-seekable-cache', 'no');
      await nativePlayer.setProperty('demuxer-max-bytes', '32MiB');
      await nativePlayer.setProperty('demuxer-max-back-bytes', '8MiB');
      await nativePlayer.setProperty('cache-secs', '15');
      await nativePlayer.setProperty('hwdec', 'auto-safe');
      await nativePlayer.setProperty('video-sync', 'audio');
      await nativePlayer.setProperty('demuxer-readahead-secs', '3');
    } else {
      // 桌面端：大缓冲 + 安全硬解 + 高画质缩放滤镜 + HDR 色调映射防偏色
      await nativePlayer.setProperty('demuxer-max-bytes', '64MiB');
      await nativePlayer.setProperty('demuxer-max-back-bytes', '32MiB');
      await nativePlayer.setProperty('cache-secs', '30');
      await nativePlayer.setProperty('demuxer-readahead-secs', '5');
      await nativePlayer.setProperty('hwdec', 'auto-safe');
      await nativePlayer.setProperty('scale', 'spline36');
      await nativePlayer.setProperty('cscale', 'spline36');
      await nativePlayer.setProperty('dscale', 'mitchell');
      await nativePlayer.setProperty('correct-downscaling', 'yes');
      await nativePlayer.setProperty('tone-mapping', 'bt.2446a');
    }
  }

  Future<void> _applyMpvHeaders(NativePlayer nativePlayer) async {
    await nativePlayer.command(['change-list', 'http-header-fields', 'clr', '']);
    await nativePlayer.command([
      'change-list',
      'http-header-fields',
      'append',
      'Referer: https://www.bilibili.com',
    ]);
    await nativePlayer.command([
      'change-list',
      'http-header-fields',
      'append',
      'User-Agent: Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/123.0.0.0 Safari/537.36',
    ]);
  }

  void _updateSpeed(double speed) {
    player.setRate(speed);
    ref.read(playerProvider(widget.bvid).notifier).setSpeed(speed);
  }

  void _togglePlayPause() {
    if (player.state.playing) {
      player.pause();
    } else {
      if (_activePlayer != null && _activePlayer != player) {
        _activePlayer!.pause();
      }
      _activePlayer = player;
      player.play();
    }
  }

  void _adjustVolume(double delta) {
    final next = (player.state.volume + delta).clamp(0.0, 100.0);
    player.setVolume(next);
  }

  Future<void> _toggleAlwaysOnTop() async {
    final target = !_isAlwaysOnTop;
    await DesktopWindow.setAlwaysOnTop(target);
    if (!mounted) return;
    setState(() => _isAlwaysOnTop = target);
    _toast(target ? '已开启窗口置顶' : '已取消窗口置顶');
  }

  KeyEventResult _handlePlayerKeyEvent(FocusNode node, KeyEvent event) {
    if (event.logicalKey == LogicalKeyboardKey.space) {
      if (event is KeyDownEvent) _togglePlayPause();
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.keyF) {
      if (event is KeyDownEvent) {
        if (_isFullscreen) {
          _exitFullscreen();
        } else {
          _enterFullscreen();
        }
      }
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
      if (event is KeyDownEvent || event is KeyRepeatEvent) _adjustVolume(5);
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
      if (event is KeyDownEvent || event is KeyRepeatEvent) _adjustVolume(-5);
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
      if (event is KeyDownEvent) {
        _rightKeyDownTime = DateTime.now();
        _lastSpeed = ref.read(playerProvider(widget.bvid)).speed;
        _updateSpeed(3.0);
      } else if (event is KeyUpEvent) {
        _updateSpeed(_lastSpeed);
        final elapsed = DateTime.now().difference(
          _rightKeyDownTime ?? DateTime.now(),
        );
        if (elapsed.inMilliseconds < 300) {
          player.seek(player.state.position + const Duration(seconds: 5));
        }
        _rightKeyDownTime = null;
      }
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
      if (event is KeyDownEvent) {
        _leftKeyDownTime = DateTime.now();
      } else if (event is KeyUpEvent) {
        final elapsed = DateTime.now().difference(
          _leftKeyDownTime ?? DateTime.now(),
        );
        if (elapsed.inMilliseconds < 300) {
          final newPos = player.state.position - const Duration(seconds: 5);
          player.seek(newPos < Duration.zero ? Duration.zero : newPos);
        }
        _leftKeyDownTime = null;
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Future<void> _enterFullscreen() async {
    if (_isMobile) {
      await SystemChrome.setPreferredOrientations([
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    } else if (DesktopWindow.isWindows) {
      await DesktopWindow.setFullscreen(true);
    }

    if (!mounted) return;
    setState(() {
      _isFullscreen = true;
      _fullscreenControlsVisible = true;
    });
    _startFullscreenHideTimer();
  }

  Future<void> _exitFullscreen() async {
    _fullscreenHideTimer?.cancel();
    if (mounted) {
      setState(() => _isFullscreen = false);
    }

    if (_isMobile) {
      await SystemChrome.setPreferredOrientations([
        DeviceOrientation.portraitUp,
      ]);
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    } else if (DesktopWindow.isWindows) {
      await DesktopWindow.setFullscreen(false);
    }
  }

  Future<void> _showSpeedSheet() async {
    const speeds = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0, 3.0];
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF1A1A1A),
      builder: (context) {
        final currentSpeed = ref.read(playerProvider(widget.bvid)).speed;
        return SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: speeds.map((speed) {
              return ListTile(
                title: Text(
                  '${speed}x',
                  style: const TextStyle(color: Colors.white),
                ),
                trailing: currentSpeed == speed
                    ? const Icon(Icons.check, color: Color(0xFFFB7299))
                    : null,
                onTap: () {
                  _updateSpeed(speed);
                  Navigator.of(context).pop();
                },
              );
            }).toList(),
          ),
        );
      },
    );
  }

  Future<void> _showQualitySheet(VideoPlayerState state) async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF1A1A1A),
      isScrollControlled: true,
      builder: (sheetContext) {
        return Consumer(
          builder: (context, sheetRef, _) {
            final liveState = sheetRef.watch(playerProvider(widget.bvid));
            return SafeArea(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(context).height * 0.65,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                      child: Row(
                        children: [
                          const Text(
                            '清晰度与编码',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const Spacer(),
                          if (_currentAudioLabel != null)
                            Text(
                              '音轨: $_currentAudioLabel',
                              style: const TextStyle(
                                color: Colors.white54,
                                fontSize: 12,
                              ),
                            ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                      child: Wrap(
                        spacing: 8,
                        children: VideoCodecPreference.values.map((pref) {
                          final selected = liveState.codecPreference == pref;
                          return ChoiceChip(
                            label: Text(pref.label),
                            selected: selected,
                            onSelected: (_) {
                              sheetRef
                                  .read(playerProvider(widget.bvid).notifier)
                                  .changeCodecPreference(pref);
                            },
                          );
                        }).toList(),
                      ),
                    ),
                    const Divider(height: 1, color: Colors.white10),
                    Flexible(
                      child: ListView(
                        shrinkWrap: true,
                        children: liveState.availableQualities.map((quality) {
                          final qn = quality['qn'] as int;
                          final meta = quality['meta']?.toString() ?? '';
                          return ListTile(
                            title: Text(
                              quality['desc']?.toString() ?? '${qn}P',
                              style: const TextStyle(color: Colors.white),
                            ),
                            subtitle: meta.isNotEmpty
                                ? Text(
                                    meta,
                                    style: const TextStyle(
                                      color: Colors.white54,
                                      fontSize: 12,
                                    ),
                                  )
                                : null,
                            trailing: liveState.currentQuality == qn
                                ? const Icon(
                                    Icons.check,
                                    color: Color(0xFFFB7299),
                                  )
                                : null,
                            onTap: () {
                              sheetRef
                                  .read(playerProvider(widget.bvid).notifier)
                                  .changeQuality(qn);
                              Navigator.of(sheetContext).pop();
                            },
                          );
                        }).toList(),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _showSubtitleSheet(VideoPlayerState state) async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF1A1A1A),
      builder: (context) {
        return SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              ListTile(
                title: const Text('关闭字幕', style: TextStyle(color: Colors.white)),
                trailing: state.activeSubtitleTrack == null
                    ? const Icon(Icons.check, color: Color(0xFFFB7299))
                    : null,
                onTap: () {
                  ref
                      .read(playerProvider(widget.bvid).notifier)
                      .selectSubtitle(null);
                  Navigator.of(context).pop();
                },
              ),
              ...state.subtitleTracks.map((track) {
                final selected = state.activeSubtitleTrack?.lan == track.lan;
                return ListTile(
                  title: Text(
                    track.lanDoc,
                    style: const TextStyle(color: Colors.white),
                  ),
                  trailing: selected
                      ? const Icon(Icons.check, color: Color(0xFFFB7299))
                      : null,
                  onTap: () {
                    ref
                        .read(playerProvider(widget.bvid).notifier)
                        .selectSubtitle(track);
                    Navigator.of(context).pop();
                  },
                );
              }),
            ],
          ),
        );
      },
    );
  }

  Future<void> _showFavoriteSheet() async {
    final state = ref.read(playerProvider(widget.bvid));
    final aid = state.aid;
    if (aid == null) return;

    final service = ref.read(videoServiceProvider);
    final mid = await service.getCurrentUserMid();
    if (mid == null) {
      _toast('请先登录后再使用收藏功能');
      return;
    }

    final folders = await service.getFavoriteFolders(mid);
    if (!mounted) return;
    if (folders.isEmpty) {
      _toast('未找到收藏夹');
      return;
    }

    final selectedIds = <int>{};
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF1A1A1A),
      isScrollControlled: true,
      builder: (sheetContext) {
        return SafeArea(
          child: StatefulBuilder(
            builder: (context, setSheetState) {
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(height: 10),
                  const Text(
                    '选择收藏夹',
                    style: TextStyle(color: Colors.white, fontSize: 16),
                  ),
                  const SizedBox(height: 8),
                  Flexible(
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: folders.length,
                      itemBuilder: (context, index) {
                        final folder = folders[index];
                        final id = (folder['id'] as num).toInt();
                        final title = folder['title']?.toString() ?? '未命名';
                        final isSelected = selectedIds.contains(id);
                        return CheckboxListTile(
                          value: isSelected,
                          title: Text(
                            title,
                            style: const TextStyle(color: Colors.white),
                          ),
                          activeColor: const Color(0xFFFB7299),
                          onChanged: (checked) {
                            setSheetState(() {
                              if (checked == true) {
                                selectedIds.add(id);
                              } else {
                                selectedIds.remove(id);
                              }
                            });
                          },
                        );
                      },
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        onPressed: selectedIds.isEmpty
                            ? null
                            : () async {
                                try {
                                  await ref
                                      .read(playerProvider(widget.bvid).notifier)
                                      .addToFavorite(
                                        aid: aid,
                                        folderIds: selectedIds.toList(),
                                      );
                                  if (sheetContext.mounted) {
                                    Navigator.of(sheetContext).pop();
                                  }
                                  _toast('收藏成功');
                                } catch (e) {
                                  _toast('收藏失败: $e');
                                }
                              },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFFB7299),
                          foregroundColor: Colors.white,
                        ),
                        child: const Text('确认收藏'),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<VideoPlayerState>(playerProvider(widget.bvid), (previous, next) {
      final urlChanged = next.playUrlInfo != previous?.playUrlInfo;
      final qualityChanged =
          previous != null && next.currentQuality != previous.currentQuality;
      final codecChanged =
          previous != null && next.codecPreference != previous.codecPreference;
      final cidChanged =
          previous != null && next.currentCid != previous.currentCid;

      if (next.playUrlInfo != null &&
          (urlChanged || qualityChanged || codecChanged || cidChanged)) {
        _playVideo(
          next,
          preservePosition: (qualityChanged || codecChanged) && !cidChanged,
        );
      }

      if (previous != null &&
          next.speed != previous.speed &&
          next.speed != player.state.rate) {
        player.setRate(next.speed);
      }
    });

    final playerState = ref.watch(playerProvider(widget.bvid));
    final notifier = ref.read(playerProvider(widget.bvid).notifier);

    return PopScope(
      canPop: !_isFullscreen,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _isFullscreen) _exitFullscreen();
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: _isFullscreen
            ? null
            : AppBar(
                title: Text(
                  playerState.videoInfo?['title']?.toString() ?? '播放中',
                  overflow: TextOverflow.ellipsis,
                ),
                backgroundColor: Colors.black,
                elevation: 0,
              ),
        body: Focus(
          autofocus: true,
          onKeyEvent: (node, event) {
            if (_isFullscreen) {
              _onFullscreenInteraction();
              if (event is KeyDownEvent &&
                  event.logicalKey == LogicalKeyboardKey.escape) {
                _exitFullscreen();
                return KeyEventResult.handled;
              }
            }
            return _handlePlayerKeyEvent(node, event);
          },
          child: LayoutBuilder(
            builder: (context, constraints) {
              final maxVideoHeight = constraints.maxHeight * 0.54;
              final desiredHeight = constraints.maxWidth * 9 / 16;
              final videoHeight = _isFullscreen
                  ? constraints.maxHeight
                  : (desiredHeight > maxVideoHeight
                        ? maxVideoHeight
                        : desiredHeight);
              final videoWidth = _isFullscreen
                  ? constraints.maxWidth
                  : videoHeight * 16 / 9;

              return Column(
                children: [
                  SizedBox(
                    height: videoHeight,
                    child: Center(
                      child: SizedBox(
                        width: videoWidth,
                        height: videoHeight,
                        child: Listener(
                          onPointerSignal: (event) {
                            if (DesktopWindow.isWindows &&
                                event is PointerScrollEvent) {
                              _adjustVolume(event.scrollDelta.dy < 0 ? 5 : -5);
                              if (_isFullscreen) _onFullscreenInteraction();
                            }
                          },
                          child: MouseRegion(
                            onHover: (_) {
                              if (_isFullscreen) _onFullscreenInteraction();
                            },
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () {
                                if (_isFullscreen) {
                                  if (_fullscreenControlsVisible) {
                                    _togglePlayPause();
                                  }
                                  _onFullscreenInteraction();
                                } else {
                                  _togglePlayPause();
                                }
                              },
                              onDoubleTap: () {
                                if (_isFullscreen) {
                                  _exitFullscreen();
                                } else {
                                  _enterFullscreen();
                                }
                              },
                              onLongPressStart: (_) {
                                if (_isFullscreen) _onFullscreenInteraction();
                                _lastSpeed = playerState.speed;
                                _updateSpeed(3.0);
                              },
                              onLongPressEnd: (_) {
                                _updateSpeed(_lastSpeed);
                              },
                              onPanUpdate: (_) {
                                if (_isFullscreen) _onFullscreenInteraction();
                              },
                              child: Stack(
                                children: [
                                  Positioned.fill(
                                    child: Video(
                                      controller: controller,
                                      controls: NoVideoControls,
                                    ),
                                  ),
                                  if (playerState.subtitleCues.isNotEmpty)
                                    SubtitleOverlay(
                                      player: player,
                                      cues: playerState.subtitleCues,
                                      bottomPadding: _isFullscreen ? 78 : 66,
                                    ),
                                  if (playerState.isLoading)
                                    Positioned.fill(
                                      child: Container(
                                        color: Colors.black,
                                        child: const Center(
                                          child: CircularProgressIndicator(
                                            color: Color(0xFFFB7299),
                                          ),
                                        ),
                                      ),
                                    ),
                                  if (!playerState.isLoading &&
                                      playerState.error != null)
                                    Positioned.fill(
                                      child: Container(
                                        color: Colors.black,
                                        padding: const EdgeInsets.all(16),
                                        child: Center(
                                          child: Column(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Text(
                                                '加载失败: ${playerState.error}',
                                                textAlign: TextAlign.center,
                                                style: const TextStyle(
                                                  color: Colors.white,
                                                ),
                                              ),
                                              const SizedBox(height: 12),
                                              ElevatedButton(
                                                onPressed: () =>
                                                    notifier.loadVideo(),
                                                child: const Text('重试'),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  if (!playerState.isLoading &&
                                      playerState.error == null)
                                    Positioned.fill(
                                      child: IgnorePointer(
                                        child: StreamBuilder<bool>(
                                          stream: player.stream.playing,
                                          initialData: player.state.playing,
                                          builder: (context, snapshot) {
                                            final isPlaying =
                                                snapshot.data ?? true;
                                            if (isPlaying) {
                                              return const SizedBox.shrink();
                                            }
                                            return Center(
                                              child: Container(
                                                padding: const EdgeInsets.all(
                                                  12,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: Colors.black
                                                      .withValues(alpha: 0.55),
                                                  shape: BoxShape.circle,
                                                ),
                                                child: const Icon(
                                                  Icons.play_arrow,
                                                  size: 36,
                                                  color: Colors.white,
                                                ),
                                              ),
                                            );
                                          },
                                        ),
                                      ),
                                    ),
                                  if (_isFullscreen)
                                    Positioned(
                                      top: 16,
                                      right: 16,
                                      child: AnimatedOpacity(
                                        opacity: _fullscreenControlsVisible
                                            ? 1.0
                                            : 0.0,
                                        duration: const Duration(
                                          milliseconds: 250,
                                        ),
                                        child: IgnorePointer(
                                          ignoring: !_fullscreenControlsVisible,
                                          child: IconButton(
                                            onPressed: _exitFullscreen,
                                            icon: const Icon(
                                              Icons.close,
                                              color: Colors.white,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  if (!playerState.isLoading &&
                                      playerState.error == null)
                                    Positioned(
                                      left: 0,
                                      right: 0,
                                      bottom: 0,
                                      child: _isFullscreen
                                          ? AnimatedOpacity(
                                              opacity:
                                                  _fullscreenControlsVisible
                                                      ? 1.0
                                                      : 0.0,
                                              duration: const Duration(
                                                milliseconds: 250,
                                              ),
                                              child: IgnorePointer(
                                                ignoring:
                                                    !_fullscreenControlsVisible,
                                                child: _buildControls(
                                                  playerState,
                                                ),
                                              ),
                                            )
                                          : _buildControls(playerState),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (!_isFullscreen) ...[
                    if (playerState.hasMultiPages || playerState.hasUgcSeason)
                      EpisodeSection(
                        currentBvid: widget.bvid,
                        state: playerState,
                        onSelectPage: (cid) => notifier.switchPage(cid),
                        onSelectCollectionEpisode: (epBvid) =>
                            context.pushReplacement('/player/$epBvid'),
                        onToggleAutoPlayNext: (val) =>
                            notifier.setAutoPlayNext(val),
                      ),
                    Expanded(
                      child: VideoInfoSection(
                        bvid: widget.bvid,
                        state: playerState,
                        onToggleLike: () async {
                          try {
                            await notifier.toggleLike();
                          } catch (e) {
                            _toast('点赞失败: $e');
                          }
                        },
                        onGiveCoin: () async {
                          try {
                            await notifier.giveCoin();
                          } catch (e) {
                            _toast('投币失败: $e');
                          }
                        },
                        onFavoriteTap: _showFavoriteSheet,
                        onAddToView: () async {
                          try {
                            await notifier.addToView();
                            _toast('已加入稍后再看');
                          } catch (e) {
                            _toast('操作失败: $e');
                          }
                        },
                        onAuthorTap: (mid) {
                          _isPageVisible = false;
                          _openGeneration++;
                          player.pause();
                          _saveAndReportProgress(reportRemote: true);
                          context.push('/up/$mid');
                        },
                        onExpandComments: () => notifier.loadComments(),
                      ),
                    ),
                  ],
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildControls(VideoPlayerState playerState) {
    return PlayerControls(
      player: player,
      state: playerState,
      isFullscreen: _isFullscreen,
      isAlwaysOnTop: _isAlwaysOnTop,
      onTogglePlayPause: _togglePlayPause,
      onQualityTap: () => _showQualitySheet(playerState),
      onSpeedTap: _showSpeedSheet,
      onSubtitleTap: playerState.subtitleTracks.isNotEmpty
          ? () => _showSubtitleSheet(playerState)
          : null,
      onFullscreenTap: _isFullscreen ? _exitFullscreen : _enterFullscreen,
      onToggleAlwaysOnTop: _toggleAlwaysOnTop,
    );
  }
}
