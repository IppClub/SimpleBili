import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import '../../../core/models.dart';

/// 独立字幕叠加层：仅在播放位置变化时局部重绘，不触发整个播放器页面重建
class SubtitleOverlay extends StatelessWidget {
  final Player player;
  final List<SubtitleCue> cues;
  final double bottomPadding;

  const SubtitleOverlay({
    super.key,
    required this.player,
    required this.cues,
    this.bottomPadding = 54,
  });

  String? _findCue(double seconds) {
    if (cues.isEmpty) return null;
    int low = 0;
    int high = cues.length - 1;
    while (low <= high) {
      final mid = (low + high) >> 1;
      final cue = cues[mid];
      if (seconds < cue.from) {
        high = mid - 1;
      } else if (seconds > cue.to) {
        low = mid + 1;
      } else {
        return cue.content;
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    if (cues.isEmpty) return const SizedBox.shrink();

    return Positioned(
      left: 24,
      right: 24,
      bottom: bottomPadding,
      child: IgnorePointer(
        child: StreamBuilder<Duration>(
          stream: player.stream.position,
          initialData: player.state.position,
          builder: (context, snapshot) {
            final sec = (snapshot.data ?? Duration.zero).inMilliseconds / 1000.0;
            final text = _findCue(sec);
            if (text == null || text.isEmpty) return const SizedBox.shrink();

            return Center(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.68),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  text,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    height: 1.3,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
