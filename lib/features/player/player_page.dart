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
import '../../core/watch_progress_store.dart';
import 'player_provider.dart';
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

class _PlayerPageState extends ConsumerState<PlayerPage> {
  late final Player player;
  late final VideoController controller;

  StreamSubscription<PlayerLog>? _logSub;
  StreamSubscription<String>? _errorSub;
  StreamSubscription<bool>? _completedSub;
  Timer? _fullscreenHideTimer;
  Timer? _progressTimer;

  String? _currentUrl;
  int? _currentQuality;
  int? _currentCid;
  int _openGeneration = 0;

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
    player = Player(
      configuration: const PlayerConfiguration(
        bufferSize: 32 * 1024 * 1024,
        logLevel: MPVLogLevel.warn,
      ),
    );

    if (player.platform is NativePlayer) {
      final nativePlayer = player.platform as NativePlayer;
      if (_isMobile) {
        nativePlayer.setProperty('demuxer-max-bytes', '32MiB');
        nativePlayer.setProperty('demuxer-max-back-bytes', '16MiB');
        nativePlayer.setProperty('cache-secs', '15');
        nativePlayer.setProperty('hwdec', 'auto');
        nativePlayer.setProperty('vd-lavc-dr', 'yes');
        nativePlayer.setProperty('vd-lavc-fast', 'yes');
        nativePlayer.setProperty('video-sync', 'audio');
        nativePlayer.setProperty('autosync', '30');
        nativePlayer.setProperty('demuxer-readahead-secs', '3');
        nativePlayer.setProperty('hr-seek', 'yes');
      } else {
        nativePlayer.setProperty('demuxer-max-bytes', '64MiB');
        nativePlayer.setProperty('demuxer-max-back-bytes', '32MiB');
        nativePlayer.setProperty('cache-secs', '30');
      }
    }

    controller = VideoController(player);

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
  void dispose() {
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

  static String? _pickStreamUrl(Map<String, dynamic> stream) {
    final base = stream['base_url']?.toString() ?? stream['baseUrl']?.toString();
    if (base != null && base.isNotEmpty) return base;
    final backups =
        (stream['backup_url'] ?? stream['backupUrl']) as List<dynamic>?;
    if (backups != null && backups.isNotEmpty) {
      return backups.first?.toString();
    }
    return null;
  }

  Future<void> _playVideo(
    VideoPlayerState playerState, {
    bool preservePosition = false,
  }) async {
    final playUrlInfo = playerState.playUrlInfo;
    if (playUrlInfo == null) return;

    String? videoUrl;
    String? audioUrl;
    final currentQn = playerState.currentQuality;
    final currentCid = playerState.currentCid;

    final bool cidChanged = currentCid != null && currentCid != _currentCid;
    if (cidChanged) {
      await _saveAndReportProgress(reportRemote: true);
      _currentUrl = null;
      _currentCid = currentCid;
    }

    if (playUrlInfo['dash'] is Map) {
      final dash = playUrlInfo['dash'] as Map<String, dynamic>;
      final videos = (dash['video'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .toList();
      final audios = (dash['audio'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .toList();

      if (videos.isNotEmpty) {
        final matchQn = videos
            .where((v) => (v['id'] as num?)?.toInt() == currentQn)
            .toList();
        final candidates = matchQn.isNotEmpty ? matchQn : videos;

        if (_isMobile) {
          final avcStream = candidates
              .where((v) => (v['codecs'] ?? '').toString().startsWith('avc'))
              .toList();
          final selected = avcStream.isNotEmpty
              ? avcStream.first
              : candidates.last;
          videoUrl = _pickStreamUrl(selected);
        } else {
          videoUrl = _pickStreamUrl(candidates.first);
        }
      }

      if (audios.isNotEmpty) {
        final dolbyAudio = dash['dolby']?['audio'] as List<dynamic>?;
        final flacAudio = dash['flac']?['audio'] as Map<String, dynamic>?;
        if (flacAudio != null) {
          audioUrl = _pickStreamUrl(flacAudio);
        } else if (dolbyAudio != null &&
            dolbyAudio.isNotEmpty &&
            dolbyAudio.first is Map<String, dynamic>) {
          audioUrl = _pickStreamUrl(dolbyAudio.first as Map<String, dynamic>);
        } else {
          final sortedAudios = List<Map<String, dynamic>>.from(audios)
            ..sort(
              (a, b) => ((b['bandwidth'] as num?)?.toInt() ?? 0).compareTo(
                (a['bandwidth'] as num?)?.toInt() ?? 0,
              ),
            );
          audioUrl = _pickStreamUrl(sortedAudios.first);
        }
      }
    } else if (playUrlInfo['durl'] is List &&
        (playUrlInfo['durl'] as List).isNotEmpty) {
      videoUrl = playUrlInfo['durl'][0]['url']?.toString();
    }

    if (videoUrl == null ||
        (videoUrl == _currentUrl && currentQn == _currentQuality)) {
      return;
    }

    Duration? resumePosition;
    if (preservePosition && !cidChanged) {
      final pos = player.state.position;
      if (pos > const Duration(seconds: 1)) {
        resumePosition = pos;
      }
    } else if (currentCid != null) {
      final savedSec = await WatchProgressStore.getProgressSeconds(
        widget.bvid,
        currentCid,
      );
      if (savedSec != null && savedSec > 3) {
        resumePosition = Duration(seconds: savedSec);
      }
    }

    final int myGen = ++_openGeneration;
    _currentUrl = videoUrl;
    _currentQuality = currentQn;

    final headers = {
      'User-Agent':
          'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/123.0.0.0 Safari/537.36',
      'Referer': 'https://www.bilibili.com',
    };

    debugPrint('[SimpleBili] videoUrl: ${Formatters.safePreview(videoUrl)}');
    debugPrint('[SimpleBili] audioUrl: ${Formatters.safePreview(audioUrl)}');

    if (player.platform is NativePlayer) {
      final nativePlayer = player.platform as NativePlayer;
      await _applyMpvHeaders(nativePlayer);
      await nativePlayer.setProperty(
        'audio-files',
        _isMobile ? '' : (audioUrl ?? ''),
      );
    }

    if (!mounted || myGen != _openGeneration) return;
    await player.open(Media(videoUrl, httpHeaders: headers));

    if (!mounted || myGen != _openGeneration) return;

    if (_isMobile && audioUrl != null && player.platform is NativePlayer) {
      final nativePlayer = player.platform as NativePlayer;
      await player.stream.duration
          .firstWhere((d) => d > Duration.zero)
          .timeout(const Duration(seconds: 6), onTimeout: () => Duration.zero);
      if (!mounted || myGen != _openGeneration) return;
      await _applyMpvHeaders(nativePlayer);
      await nativePlayer.command(['audio-add', audioUrl, 'select']);
      await player.seek(resumePosition ?? Duration.zero);
    } else if (resumePosition != null) {
      await player.stream.duration
          .firstWhere((d) => d > Duration.zero)
          .timeout(const Duration(seconds: 5), onTimeout: () => Duration.zero);
      if (!mounted || myGen != _openGeneration) return;
      await player.seek(resumePosition);
    }

    if (resumePosition != null && !preservePosition && mounted) {
      _toast('已自动续播至 ${Formatters.formatDuration(resumePosition)}');
    }

    if (playerState.speed != player.state.rate) {
      await player.setRate(playerState.speed);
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
      builder: (context) {
        return SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: state.availableQualities.map((quality) {
              final qn = quality['qn'] as int;
              return ListTile(
                title: Text(
                  quality['desc']?.toString() ?? '${qn}P',
                  style: const TextStyle(color: Colors.white),
                ),
                trailing: state.currentQuality == qn
                    ? const Icon(Icons.check, color: Color(0xFFFB7299))
                    : null,
                onTap: () {
                  ref
                      .read(playerProvider(widget.bvid).notifier)
                      .changeQuality(qn);
                  Navigator.of(context).pop();
                },
              );
            }).toList(),
          ),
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
      final cidChanged =
          previous != null && next.currentCid != previous.currentCid;

      if (next.playUrlInfo != null &&
          (urlChanged || qualityChanged || cidChanged)) {
        _playVideo(next, preservePosition: qualityChanged && !cidChanged);
      }

      if (next.speed != player.state.rate) {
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
                                if (!_isFullscreen) {
                                  _toast('3.0x 倍速播放中...');
                                }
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
                            final liked = await notifier.toggleLike();
                            _toast(liked ? '点赞成功' : '已取消点赞');
                          } catch (e) {
                            _toast('点赞失败: $e');
                          }
                        },
                        onGiveCoin: () async {
                          try {
                            await notifier.giveCoin();
                            _toast('投币成功');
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
                        onAuthorTap: (mid) => context.push('/up/$mid'),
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
