import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import '../../../core/desktop_window.dart';
import '../../../core/formatters.dart';
import '../player_provider.dart';

/// 独立播放器控制栏：把高频的进度/缓冲/音量流隔离在此组件内部
class PlayerControls extends StatefulWidget {
  final Player player;
  final VideoPlayerState state;
  final bool isFullscreen;
  final bool isAlwaysOnTop;
  final VoidCallback onTogglePlayPause;
  final VoidCallback onQualityTap;
  final VoidCallback onSpeedTap;
  final VoidCallback? onSubtitleTap;
  final VoidCallback onFullscreenTap;
  final VoidCallback? onToggleAlwaysOnTop;

  const PlayerControls({
    super.key,
    required this.player,
    required this.state,
    required this.isFullscreen,
    required this.isAlwaysOnTop,
    required this.onTogglePlayPause,
    required this.onQualityTap,
    required this.onSpeedTap,
    this.onSubtitleTap,
    required this.onFullscreenTap,
    this.onToggleAlwaysOnTop,
  });

  @override
  State<PlayerControls> createState() => _PlayerControlsState();
}

class _PlayerControlsState extends State<PlayerControls> {
  bool _isSeeking = false;
  double _seekValueMs = 0;

  String _currentQualityLabel() {
    final current = widget.state.availableQualities.firstWhere(
      (q) => q['qn'] == widget.state.currentQuality,
      orElse: () => {'desc': '自动'},
    );
    return current['desc']?.toString() ?? '自动';
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 12, 10, 6),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.black.withValues(alpha: 0.0),
            Colors.black.withValues(alpha: 0.72),
          ],
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildProgressRow(),
          Row(
            children: [
              StreamBuilder<bool>(
                stream: widget.player.stream.playing,
                initialData: widget.player.state.playing,
                builder: (context, snapshot) {
                  final playing = snapshot.data ?? false;
                  return IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed: widget.onTogglePlayPause,
                    icon: Icon(
                      playing ? Icons.pause : Icons.play_arrow,
                      color: Colors.white,
                      size: 22,
                    ),
                    tooltip: playing ? '暂停 (Space)' : '播放 (Space)',
                  );
                },
              ),
              if (DesktopWindow.isWindows) _buildVolumeControl(),
              const Spacer(),
              if (widget.onSubtitleTap != null &&
                  widget.state.subtitleTracks.isNotEmpty) ...[
                _buildControlPill(
                  widget.state.activeSubtitleTrack != null ? '字幕: 开' : '字幕',
                  active: widget.state.activeSubtitleTrack != null,
                  onTap: widget.onSubtitleTap!,
                ),
                const SizedBox(width: 8),
              ],
              _buildControlPill(
                _currentQualityLabel(),
                onTap: widget.onQualityTap,
              ),
              const SizedBox(width: 8),
              _buildControlPill(
                '${widget.state.speed}x',
                onTap: widget.onSpeedTap,
              ),
              if (DesktopWindow.isWindows &&
                  widget.onToggleAlwaysOnTop != null &&
                  !widget.isFullscreen) ...[
                const SizedBox(width: 4),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: widget.onToggleAlwaysOnTop,
                  icon: Icon(
                    widget.isAlwaysOnTop
                        ? Icons.push_pin
                        : Icons.push_pin_outlined,
                    color: widget.isAlwaysOnTop
                        ? const Color(0xFFFB7299)
                        : Colors.white70,
                    size: 19,
                  ),
                  tooltip: widget.isAlwaysOnTop ? '取消置顶' : '窗口置顶',
                ),
              ],
              IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: widget.onFullscreenTap,
                icon: Icon(
                  widget.isFullscreen
                      ? Icons.fullscreen_exit
                      : Icons.fullscreen,
                  color: Colors.white,
                ),
                tooltip: widget.isFullscreen ? '退出全屏 (Esc)' : '全屏 (F)',
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildVolumeControl() {
    return StreamBuilder<double>(
      stream: widget.player.stream.volume,
      initialData: widget.player.state.volume,
      builder: (context, snapshot) {
        final vol = (snapshot.data ?? 100.0).clamp(0.0, 100.0);
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              visualDensity: VisualDensity.compact,
              onPressed: () {
                widget.player.setVolume(vol > 0 ? 0 : 100);
              },
              icon: Icon(
                vol == 0
                    ? Icons.volume_off
                    : (vol < 50 ? Icons.volume_down : Icons.volume_up),
                color: Colors.white70,
                size: 19,
              ),
              tooltip: '静音/恢复',
            ),
            SizedBox(
              width: 76,
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 2.5,
                  thumbShape: const RoundSliderThumbShape(
                    enabledThumbRadius: 5,
                  ),
                  overlayShape: const RoundSliderOverlayShape(
                    overlayRadius: 10,
                  ),
                  activeTrackColor: Colors.white,
                  inactiveTrackColor: Colors.white24,
                  thumbColor: Colors.white,
                ),
                child: Slider(
                  value: vol,
                  min: 0,
                  max: 100,
                  onChanged: (value) => widget.player.setVolume(value),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildProgressRow() {
    return StreamBuilder<Duration>(
      stream: widget.player.stream.position,
      initialData: widget.player.state.position,
      builder: (context, posSnap) {
        final position = posSnap.data ?? Duration.zero;
        return StreamBuilder<Duration>(
          stream: widget.player.stream.duration,
          initialData: widget.player.state.duration,
          builder: (context, durSnap) {
            final duration = durSnap.data ?? Duration.zero;
            final maxMs = duration.inMilliseconds.toDouble();
            final valueMs = _isSeeking
                ? _seekValueMs.clamp(0.0, maxMs == 0 ? 0.0 : maxMs)
                : position.inMilliseconds
                      .toDouble()
                      .clamp(0.0, maxMs == 0 ? 0.0 : maxMs);

            return StreamBuilder<Duration>(
              stream: widget.player.stream.buffer,
              initialData: widget.player.state.buffer,
              builder: (context, bufSnap) {
                final bufferMs = (bufSnap.data ?? Duration.zero).inMilliseconds
                    .toDouble()
                    .clamp(0.0, maxMs == 0 ? 0.0 : maxMs);

                return Row(
                  children: [
                    Text(
                      '${Formatters.formatDuration(position)} / ${Formatters.formatDuration(duration)}',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 12,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          trackHeight: 3.5,
                          thumbShape: const RoundSliderThumbShape(
                            enabledThumbRadius: 6,
                          ),
                          overlayShape: const RoundSliderOverlayShape(
                            overlayRadius: 12,
                          ),
                          activeTrackColor: const Color(0xFFFB7299),
                          secondaryActiveTrackColor: Colors.white54,
                          inactiveTrackColor: Colors.white24,
                          thumbColor: const Color(0xFFFB7299),
                        ),
                        child: Slider(
                          value: maxMs == 0 ? 0.0 : valueMs,
                          secondaryTrackValue: maxMs == 0 ? 0.0 : bufferMs,
                          min: 0.0,
                          max: maxMs == 0 ? 1.0 : maxMs,
                          onChangeStart: (value) {
                            setState(() {
                              _isSeeking = true;
                              _seekValueMs = value;
                            });
                          },
                          onChanged: (value) {
                            setState(() {
                              _seekValueMs = value;
                            });
                          },
                          onChangeEnd: (value) {
                            widget.player.seek(
                              Duration(milliseconds: value.toInt()),
                            );
                            setState(() {
                              _isSeeking = false;
                            });
                          },
                        ),
                      ),
                    ),
                  ],
                );
              },
            );
          },
        );
      },
    );
  }

  Widget _buildControlPill(
    String label, {
    required VoidCallback onTap,
    bool active = false,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: active
              ? const Color(0xFFFB7299).withValues(alpha: 0.25)
              : Colors.black.withValues(alpha: 0.4),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: active ? const Color(0xFFFB7299) : Colors.white24,
            width: 1,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: active ? const Color(0xFFFB7299) : Colors.white,
            fontSize: 12,
          ),
        ),
      ),
    );
  }
}
