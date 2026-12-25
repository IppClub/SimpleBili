import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import '../../../core/formatters.dart';
import '../player_provider.dart';

/// 多 P 选集与合集组件：仅在 currentCid 真正变化时触发自动滚动定位
class EpisodeSection extends StatefulWidget {
  final String currentBvid;
  final VideoPlayerState state;
  final ValueChanged<int> onSelectPage;
  final ValueChanged<String> onSelectCollectionEpisode;
  final ValueChanged<bool> onToggleAutoPlayNext;

  const EpisodeSection({
    super.key,
    required this.currentBvid,
    required this.state,
    required this.onSelectPage,
    required this.onSelectCollectionEpisode,
    required this.onToggleAutoPlayNext,
  });

  @override
  State<EpisodeSection> createState() => _EpisodeSectionState();
}

class _EpisodeSectionState extends State<EpisodeSection> {
  final ScrollController _pagesScrollController = ScrollController();
  final GlobalKey _activePageKey = GlobalKey();
  int? _lastScrolledCid;

  @override
  void initState() {
    super.initState();
    _scheduleScrollToActivePage();
  }

  @override
  void didUpdateWidget(EpisodeSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.state.currentCid != _lastScrolledCid) {
      _scheduleScrollToActivePage();
    }
  }

  @override
  void dispose() {
    _pagesScrollController.dispose();
    super.dispose();
  }

  void _scheduleScrollToActivePage() {
    final cid = widget.state.currentCid;
    if (cid == null || !widget.state.hasMultiPages) return;
    _lastScrolledCid = cid;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final ctx = _activePageKey.currentContext;
      if (ctx != null) {
        Scrollable.ensureVisible(
          ctx,
          alignment: 0.1,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Color(0xFF1A1A1A),
        border: Border(bottom: BorderSide(color: Colors.white10)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.state.hasMultiPages) _buildPagesList(),
          if (widget.state.hasUgcSeason) _buildUgcSeasonList(),
        ],
      ),
    );
  }

  Widget _buildPagesList() {
    final pages = widget.state.pages;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 12, 6),
          child: Row(
            children: [
              Text(
                '视频选集 (${pages.length}P)',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const Spacer(),
              const Text(
                '自动连播',
                style: TextStyle(color: Colors.white54, fontSize: 12),
              ),
              Transform.scale(
                scale: 0.78,
                child: Switch(
                  value: widget.state.autoPlayNext,
                  activeThumbColor: const Color(0xFFFB7299),
                  onChanged: widget.onToggleAutoPlayNext,
                ),
              ),
            ],
          ),
        ),
        SizedBox(
          height: 44,
          child: Listener(
            onPointerSignal: (event) {
              if (event is PointerScrollEvent &&
                  _pagesScrollController.hasClients) {
                _pagesScrollController.jumpTo(
                  (_pagesScrollController.offset + event.scrollDelta.dy).clamp(
                    0.0,
                    _pagesScrollController.position.maxScrollExtent,
                  ),
                );
              }
            },
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              controller: _pagesScrollController,
              itemCount: pages.length,
              itemBuilder: (context, index) {
                final page = pages[index];
                final cid = (page['cid'] as num).toInt();
                final pageNum = (page['page'] as num?)?.toInt() ?? (index + 1);
                final part = page['part']?.toString() ?? 'P$pageNum';
                final isActive = cid == widget.state.currentCid;
                return Padding(
                  key: isActive ? _activePageKey : null,
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: InkWell(
                    onTap: () => widget.onSelectPage(cid),
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      constraints: const BoxConstraints(minWidth: 48),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: isActive
                            ? const Color(0xFFFB7299)
                            : Colors.white.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(8),
                        border: isActive
                            ? null
                            : Border.all(color: Colors.white12),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        pages.length <= 20 ? part : 'P$pageNum',
                        style: TextStyle(
                          color: isActive ? Colors.white : Colors.white70,
                          fontSize: 12,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        const SizedBox(height: 8),
      ],
    );
  }

  Widget _buildUgcSeasonList() {
    final season = widget.state.ugcSeason!;
    final sections = season['sections'] as List<dynamic>? ?? const [];
    final seasonTitle = season['title']?.toString() ?? '合集';

    final episodes = <Map<String, dynamic>>[];
    for (final section in sections) {
      if (section is Map) {
        final list = section['episodes'] as List<dynamic>? ?? const [];
        episodes.addAll(list.whereType<Map<String, dynamic>>());
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Text(
            '合集: $seasonTitle (${episodes.length})',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 14,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 200),
          child: ListView.builder(
            shrinkWrap: true,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            itemCount: episodes.length,
            itemBuilder: (context, index) {
              final ep = episodes[index];
              final arc = ep['arc'] as Map<String, dynamic>? ?? const {};
              final epBvid = ep['bvid']?.toString() ?? '';
              final title =
                  arc['title']?.toString() ?? ep['title']?.toString() ?? '未知标题';
              final duration = (arc['duration'] as num?)?.toInt() ?? 0;
              final isActive = epBvid == widget.currentBvid;

              return ListTile(
                dense: true,
                visualDensity: const VisualDensity(vertical: -2),
                contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                leading: isActive
                    ? const Icon(
                        Icons.play_arrow,
                        color: Color(0xFFFB7299),
                        size: 18,
                      )
                    : Text(
                        '${index + 1}',
                        style: const TextStyle(
                          color: Colors.white38,
                          fontSize: 13,
                        ),
                      ),
                title: Text(
                  title,
                  style: TextStyle(
                    color: isActive ? const Color(0xFFFB7299) : Colors.white70,
                    fontSize: 13,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: Text(
                  Formatters.formatSeconds(duration),
                  style: const TextStyle(color: Colors.white38, fontSize: 12),
                ),
                onTap: () {
                  if (!isActive && epBvid.isNotEmpty) {
                    widget.onSelectCollectionEpisode(epBvid);
                  }
                },
              );
            },
          ),
        ),
        const SizedBox(height: 8),
      ],
    );
  }
}
