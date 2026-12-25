import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/formatters.dart';
import '../../../core/models.dart';
import '../../../shared/image_cache_manager.dart';
import '../player_provider.dart';

/// 播放页互动栏 + 视频简介 + 可点击 UP 主跳转 + 默认折叠的只读精选评论
class VideoInfoSection extends StatefulWidget {
  final String bvid;
  final VideoPlayerState state;
  final VoidCallback onToggleLike;
  final VoidCallback onGiveCoin;
  final VoidCallback onFavoriteTap;
  final VoidCallback onAddToView;
  final ValueChanged<String> onAuthorTap;
  final VoidCallback onExpandComments;

  const VideoInfoSection({
    super.key,
    required this.bvid,
    required this.state,
    required this.onToggleLike,
    required this.onGiveCoin,
    required this.onFavoriteTap,
    required this.onAddToView,
    required this.onAuthorTap,
    required this.onExpandComments,
  });

  @override
  State<VideoInfoSection> createState() => _VideoInfoSectionState();
}

class _VideoInfoSectionState extends State<VideoInfoSection> {
  bool _commentsExpanded = false;

  @override
  Widget build(BuildContext context) {
    final info = widget.state.videoInfo ?? const <String, dynamic>{};
    final stat = info['stat'] as Map<String, dynamic>? ?? const {};
    final owner = info['owner'] as Map<String, dynamic>? ?? const {};
    final title = info['title']?.toString() ?? '加载中...';
    final desc = info['desc']?.toString() ?? '暂无简介';
    final ownerName = owner['name']?.toString() ?? '未知 UP 主';
    final ownerFace = owner['face']?.toString() ?? '';
    final ownerMid = owner['mid']?.toString() ?? '';
    final viewCount = Formatters.formatCount(stat['view'] ?? 0);

    return Column(
      children: [
        _buildEngagementBar(context, stat),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: InkWell(
                        onTap: ownerMid.isNotEmpty
                            ? () => widget.onAuthorTap(ownerMid)
                            : null,
                        borderRadius: BorderRadius.circular(8),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (ownerFace.isNotEmpty)
                                ClipOval(
                                  child: CachedImage(
                                    url: ownerFace,
                                    width: 28,
                                    height: 28,
                                    thumbWidth: 64,
                                    thumbHeight: 64,
                                    fit: BoxFit.cover,
                                  ),
                                )
                              else
                                const Icon(
                                  Icons.person,
                                  size: 20,
                                  color: Color(0xFFFB7299),
                                ),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  ownerName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w500,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                              if (ownerMid.isNotEmpty) ...[
                                const SizedBox(width: 4),
                                const Icon(
                                  Icons.chevron_right,
                                  size: 16,
                                  color: Colors.white38,
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                    const Icon(
                      Icons.play_circle_outline,
                      size: 16,
                      color: Colors.white38,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      viewCount,
                      style: const TextStyle(
                        color: Colors.white38,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                const Text(
                  '视频简介',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: Colors.white60,
                  ),
                ),
                const SizedBox(height: 8),
                SelectableText(
                  desc.isEmpty ? '暂无简介' : desc,
                  style: const TextStyle(
                    height: 1.55,
                    color: Colors.white54,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 20),
                _buildCollapsibleComments(stat['reply']),
                const SizedBox(height: 48),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildEngagementBar(BuildContext context, Map<String, dynamic> stat) {
    final like = Formatters.formatCount(stat['like'] ?? 0);
    final coin = Formatters.formatCount(stat['coin'] ?? 0);
    final favorite = Formatters.formatCount(stat['favorite'] ?? 0);
    final share = Formatters.formatCount(stat['share'] ?? 0);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: const BoxDecoration(
        color: Color(0xFF1A1A1A),
        border: Border(bottom: BorderSide(color: Colors.white10)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          _buildActionItem(
            icon: widget.state.isLiked
                ? Icons.thumb_up
                : Icons.thumb_up_outlined,
            label: like,
            tooltip: widget.state.isLiked ? '取消点赞' : '点赞',
            active: widget.state.isLiked,
            onTap: widget.onToggleLike,
          ),
          _buildActionItem(
            icon: widget.state.isCoined
                ? Icons.monetization_on
                : Icons.monetization_on_outlined,
            label: coin,
            tooltip: widget.state.isCoined ? '已投币' : '投币',
            active: widget.state.isCoined,
            onTap: widget.onGiveCoin,
          ),
          _buildActionItem(
            icon: widget.state.isFavoured
                ? Icons.bookmark
                : Icons.bookmark_border,
            label: favorite,
            tooltip: '收藏',
            active: widget.state.isFavoured,
            onTap: widget.onFavoriteTap,
          ),
          _buildActionItem(
            icon: Icons.watch_later_outlined,
            label: '稍后再看',
            tooltip: '加入稍后再看',
            onTap: widget.onAddToView,
          ),
          _buildActionItem(
            icon: Icons.share_outlined,
            label: share == '0' ? '分享' : share,
            tooltip: '复制视频链接',
            onTap: () {
              final url = 'https://www.bilibili.com/video/${widget.bvid}';
              Clipboard.setData(ClipboardData(text: url));
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('视频链接已复制到剪贴板'),
                  duration: Duration(seconds: 2),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildActionItem({
    required IconData icon,
    required String label,
    required String tooltip,
    bool active = false,
    required VoidCallback onTap,
  }) {
    final color = active ? const Color(0xFFFB7299) : Colors.white70;
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: active
                ? const Color(0xFFFB7299).withValues(alpha: 0.16)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 18, color: color),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  color: color,
                  fontSize: 12,
                  fontWeight: active ? FontWeight.w600 : FontWeight.normal,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCollapsibleComments(dynamic replyCount) {
    final countText = Formatters.formatCount(replyCount ?? 0);
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF17181C),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.white10),
      ),
      child: Column(
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () {
              setState(() => _commentsExpanded = !_commentsExpanded);
              if (_commentsExpanded) {
                widget.onExpandComments();
              }
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  const Icon(
                    Icons.mode_comment_outlined,
                    size: 16,
                    color: Colors.white60,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '只读精选评论 ($countText)',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: Colors.white70,
                    ),
                  ),
                  const Spacer(),
                  Icon(
                    _commentsExpanded
                        ? Icons.keyboard_arrow_up
                        : Icons.keyboard_arrow_down,
                    color: Colors.white54,
                  ),
                ],
              ),
            ),
          ),
          if (_commentsExpanded) ...[
            const Divider(height: 1, color: Colors.white10),
            if (widget.state.isLoadingComments)
              const Padding(
                padding: EdgeInsets.all(20),
                child: Center(
                  child: SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
              )
            else if (widget.state.comments.isEmpty)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text(
                  '暂无热门评论',
                  style: TextStyle(color: Colors.white38, fontSize: 12),
                ),
              )
            else
              ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: widget.state.comments.length,
                separatorBuilder: (_, _) =>
                    const Divider(height: 1, color: Colors.white10),
                itemBuilder: (context, index) =>
                    _buildCommentTile(widget.state.comments[index]),
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildCommentTile(VideoComment comment) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipOval(
            child: CachedImage(
              url: comment.avatar,
              width: 28,
              height: 28,
              thumbWidth: 64,
              thumbHeight: 64,
              fit: BoxFit.cover,
              errorBuilder: (_) => CircleAvatar(
                radius: 14,
                backgroundColor: Colors.grey[800],
                child: const Icon(Icons.person, size: 14),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        comment.uname,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: Colors.white70,
                        ),
                      ),
                    ),
                    if (comment.isPinned) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFB7299).withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: const Text(
                          '置顶',
                          style: TextStyle(
                            fontSize: 10,
                            color: Color(0xFFFB7299),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 4),
                SelectableText(
                  comment.content,
                  style: const TextStyle(
                    fontSize: 13,
                    height: 1.45,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    if (comment.date != null)
                      Text(
                        comment.date!,
                        style: const TextStyle(
                          fontSize: 11,
                          color: Colors.white38,
                        ),
                      ),
                    const Spacer(),
                    const Icon(
                      Icons.thumb_up_outlined,
                      size: 12,
                      color: Colors.white38,
                    ),
                    const SizedBox(width: 3),
                    Text(
                      Formatters.formatCount(comment.likes),
                      style: const TextStyle(
                        fontSize: 11,
                        color: Colors.white38,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
