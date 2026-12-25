/// 通用格式化与解析工具，避免在各页面重复实现
class Formatters {
  static String formatCount(dynamic value) {
    if (value == null) return '0';
    if (value is num) {
      return _formatNum(value);
    }
    final str = value.toString().trim();
    if (str.isEmpty) return '0';
    final parsed = num.tryParse(str);
    if (parsed == null) return str;
    return _formatNum(parsed);
  }

  static String _formatNum(num n) {
    if (n >= 100000000) {
      return '${(n / 100000000).toStringAsFixed(1)}亿';
    }
    if (n >= 10000) {
      return '${(n / 10000).toStringAsFixed(1)}万';
    }
    return n.toInt().toString();
  }

  static String formatDuration(Duration duration) {
    final totalSeconds = duration.inSeconds < 0 ? 0 : duration.inSeconds;
    return formatSeconds(totalSeconds);
  }

  static String formatSeconds(int totalSeconds) {
    if (totalSeconds < 0) totalSeconds = 0;
    final hours = totalSeconds ~/ 3600;
    final minutes = (totalSeconds % 3600) ~/ 60;
    final seconds = totalSeconds % 60;
    if (hours > 0) {
      return '${hours.toString().padLeft(2, '0')}:'
          '${minutes.toString().padLeft(2, '0')}:'
          '${seconds.toString().padLeft(2, '0')}';
    }
    return '${minutes.toString().padLeft(2, '0')}:'
        '${seconds.toString().padLeft(2, '0')}';
  }

  static String? formatUnixDate(dynamic timestampSeconds) {
    final ts = timestampSeconds is int
        ? timestampSeconds
        : int.tryParse(timestampSeconds?.toString() ?? '');
    if (ts == null || ts <= 0) return null;
    final dt = DateTime.fromMillisecondsSinceEpoch(ts * 1000);
    return '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
  }

  /// 安全提取嵌套统计字段
  static int parseStatValue(dynamic value) {
    if (value == null) return 0;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value.trim()) ?? 0;
    if (value is Map) {
      const keys = ['count', 'value', 'num', 'num_str', 'total'];
      for (final key in keys) {
        final parsed = parseStatValue(value[key]);
        if (parsed != 0) return parsed;
      }
    }
    return 0;
  }

  /// 从用户输入或粘贴的链接中提取 BV 号（支持纯 BV 号、bilibili.com/video/BV...）
  static String? extractBvid(String input) {
    final match = RegExp(r'BV[0-9A-Za-z]{10}').firstMatch(input.trim());
    return match?.group(0);
  }

  /// 标准化 B 站图片链接，并按需附加 CDN 缩略图后缀（大幅节省内存与带宽）
  static String normalizeBiliImageUrl(
    String rawUrl, {
    int? width,
    int? height,
  }) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) return '';
    String url = trimmed;
    if (url.startsWith('//')) {
      url = 'https:$url';
    } else if (url.startsWith('http://')) {
      url = 'https://${url.substring(7)}';
    }

    if (width == null && height == null) return url;
    // 仅对 B 站 hdslb CDN 且尚无 @ 裁剪参数的 URL 追加缩放
    if (url.contains('hdslb.com') && !url.contains('@') && !url.contains('?')) {
      if (width != null && height != null) {
        return '$url@${width}w_${height}h_1c.webp';
      }
      if (width != null) {
        return '$url@${width}w.webp';
      }
      if (height != null) {
        return '$url@${height}h.webp';
      }
    }
    return url;
  }

  /// 日志安全截断，避免 substring 越界
  static String safePreview(String? value, [int maxLen = 80]) {
    if (value == null) return 'null';
    if (value.length <= maxLen) return value;
    return '${value.substring(0, maxLen)}...';
  }

  /// 清理搜索标题中的 HTML 高亮标签并还原常见实体
  static String stripHtmlTags(String? raw) {
    if (raw == null || raw.isEmpty) return '';
    return raw
        .replaceAll(RegExp(r'<[^>]*>'), '')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'");
  }
}
