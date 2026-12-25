import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'image_cache_manager.dart';

class DynamicCard extends StatelessWidget {
  final String authorName;
  final String authorFace;
  final String publishTime;
  final String title;
  final String cover;
  final String viewCount;
  final String danmakuCount;
  final String duration;
  final String likeCount;
  final bool isLiked;
  final String commentCount;
  final String forwardCount;
  final String shareUrl;
  final VoidCallback onAuthorTap;
  final VoidCallback onTap;
  final VoidCallback? onLikeTap;
  final VoidCallback? onAddToView;

  const DynamicCard({
    super.key,
    required this.authorName,
    required this.authorFace,
    required this.publishTime,
    required this.title,
    required this.cover,
    required this.viewCount,
    required this.danmakuCount,
    required this.duration,
    required this.likeCount,
    this.isLiked = false,
    required this.commentCount,
    required this.forwardCount,
    required this.shareUrl,
    required this.onAuthorTap,
    required this.onTap,
    this.onLikeTap,
    this.onAddToView,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 6, horizontal: 12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // UP 主信息行
              Row(
                children: [
                  Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: onAuthorTap,
                      child: Row(
                        children: [
                          ClipOval(
                            child: CachedImage(
                              url: authorFace,
                              width: 40,
                              height: 40,
                              thumbWidth: 96,
                              thumbHeight: 96,
                              fit: BoxFit.cover,
                              errorBuilder: (_) => CircleAvatar(
                                radius: 20,
                                backgroundColor: Colors.grey[800],
                                child: const Icon(
                                  Icons.person,
                                  size: 20,
                                  color: Colors.white54,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  authorName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 15,
                                  ),
                                ),
                                Text(
                                  publishTime.isNotEmpty
                                      ? '$publishTime · 投稿了视频'
                                      : '投稿了视频',
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.5),
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (onAddToView != null)
                    IconButton(
                      icon: Icon(
                        Icons.watch_later_outlined,
                        size: 20,
                        color: Colors.white.withValues(alpha: 0.6),
                      ),
                      tooltip: '加入稍后再看',
                      onPressed: onAddToView,
                    ),
                ],
              ),
              const SizedBox(height: 14),
              // 视频内容区
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Stack(
                      children: [
                        CachedImage(
                          url: cover,
                          width: 168,
                          height: 94,
                          thumbWidth: 360,
                          thumbHeight: 202,
                          fit: BoxFit.cover,
                          errorBuilder: (context) => Container(
                            width: 168,
                            height: 94,
                            color: Colors.grey[900],
                          ),
                        ),
                        if (duration.isNotEmpty)
                          Positioned(
                            bottom: 4,
                            right: 4,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.72),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                duration,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 10,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                            height: 1.4,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            _buildStatIcon(
                              Icons.play_circle_outline,
                              viewCount,
                            ),
                            const SizedBox(width: 16),
                            _buildStatIcon(
                              Icons.message_outlined,
                              danmakuCount,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              const Divider(height: 1, color: Colors.white10),
              const SizedBox(height: 8),
              // 底部互动栏
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  _buildFooterAction(
                    context,
                    Icons.share_outlined,
                    forwardCount == '0' ? '分享' : forwardCount,
                    onTap: () {
                      Clipboard.setData(ClipboardData(text: shareUrl));
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('链接已复制到剪贴板'),
                          duration: Duration(seconds: 2),
                        ),
                      );
                    },
                  ),
                  _buildFooterAction(
                    context,
                    Icons.mode_comment_outlined,
                    commentCount,
                  ),
                  _buildFooterAction(
                    context,
                    isLiked ? Icons.thumb_up : Icons.thumb_up_outlined,
                    likeCount,
                    color: isLiked ? const Color(0xFFFB7299) : null,
                    onTap: onLikeTap,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStatIcon(IconData icon, String label) {
    return Row(
      children: [
        Icon(icon, size: 14, color: Colors.white.withValues(alpha: 0.45)),
        const SizedBox(width: 4),
        Text(
          label,
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.45),
            fontSize: 12,
          ),
        ),
      ],
    );
  }

  Widget _buildFooterAction(
    BuildContext context,
    IconData icon,
    String label, {
    VoidCallback? onTap,
    Color? color,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(4),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Row(
          children: [
            Icon(
              icon,
              size: 18,
              color: color ?? Colors.white.withValues(alpha: 0.6),
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                color: color ?? Colors.white.withValues(alpha: 0.6),
                fontSize: 13,
                fontWeight: color != null ? FontWeight.w600 : FontWeight.normal,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
