import 'formatters.dart';

/// 当前登录用户信息（由 /x/web-interface/nav 解析并缓存）
class CurrentUser {
  final int mid;
  final String uname;
  final String face;
  final bool isVip;

  const CurrentUser({
    required this.mid,
    required this.uname,
    required this.face,
    this.isVip = false,
  });

  factory CurrentUser.fromNavData(Map<String, dynamic> data) {
    return CurrentUser(
      mid: (data['mid'] as num?)?.toInt() ?? 0,
      uname: data['uname']?.toString() ?? '',
      face: data['face']?.toString() ?? '',
      isVip: (data['vipStatus'] as num?)?.toInt() == 1,
    );
  }
}

/// 首页关注动态中的视频条目
class DynamicVideoItem {
  final String dynamicId;
  final String bvid;
  final int? aid;
  final String title;
  final String cover;
  final String authorName;
  final String authorFace;
  final String authorMid;
  final String publishTime;
  final String viewCount;
  final String danmakuCount;
  final String duration;
  final int likeCountNum;
  final bool isLiked;
  final String commentCount;
  final String forwardCount;

  const DynamicVideoItem({
    required this.dynamicId,
    required this.bvid,
    this.aid,
    required this.title,
    required this.cover,
    required this.authorName,
    required this.authorFace,
    required this.authorMid,
    required this.publishTime,
    required this.viewCount,
    required this.danmakuCount,
    required this.duration,
    required this.likeCountNum,
    this.isLiked = false,
    required this.commentCount,
    required this.forwardCount,
  });

  String get likeCount => Formatters.formatCount(likeCountNum);

  String get shareUrl => dynamicId.isNotEmpty
      ? 'https://t.bilibili.com/$dynamicId'
      : 'https://www.bilibili.com/video/$bvid';

  DynamicVideoItem copyWith({int? likeCountNum, bool? isLiked}) {
    return DynamicVideoItem(
      dynamicId: dynamicId,
      bvid: bvid,
      aid: aid,
      title: title,
      cover: cover,
      authorName: authorName,
      authorFace: authorFace,
      authorMid: authorMid,
      publishTime: publishTime,
      viewCount: viewCount,
      danmakuCount: danmakuCount,
      duration: duration,
      likeCountNum: likeCountNum ?? this.likeCountNum,
      isLiked: isLiked ?? this.isLiked,
      commentCount: commentCount,
      forwardCount: forwardCount,
    );
  }

  Map<String, dynamic> toCacheJson() {
    return {
      'dynamicId': dynamicId,
      'bvid': bvid,
      'aid': aid,
      'title': title,
      'cover': cover,
      'authorName': authorName,
      'authorFace': authorFace,
      'authorMid': authorMid,
      'publishTime': publishTime,
      'viewCount': viewCount,
      'danmakuCount': danmakuCount,
      'duration': duration,
      'likeCountNum': likeCountNum,
      'isLiked': isLiked,
      'commentCount': commentCount,
      'forwardCount': forwardCount,
    };
  }

  factory DynamicVideoItem.fromCacheJson(Map<String, dynamic> json) {
    return DynamicVideoItem(
      dynamicId: json['dynamicId']?.toString() ?? '',
      bvid: json['bvid']?.toString() ?? '',
      aid: (json['aid'] as num?)?.toInt(),
      title: json['title']?.toString() ?? '无标题',
      cover: json['cover']?.toString() ?? '',
      authorName: json['authorName']?.toString() ?? '未知 UP 主',
      authorFace: json['authorFace']?.toString() ?? '',
      authorMid: json['authorMid']?.toString() ?? '',
      publishTime: json['publishTime']?.toString() ?? '',
      viewCount: json['viewCount']?.toString() ?? '0',
      danmakuCount: json['danmakuCount']?.toString() ?? '0',
      duration: json['duration']?.toString() ?? '',
      likeCountNum: (json['likeCountNum'] as num?)?.toInt() ?? 0,
      isLiked: json['isLiked'] == true,
      commentCount: json['commentCount']?.toString() ?? '0',
      forwardCount: json['forwardCount']?.toString() ?? '0',
    );
  }

  factory DynamicVideoItem.fromJson(Map<String, dynamic> item) {
    final modules = item['modules'] as Map<String, dynamic>? ?? const {};
    final moduleDynamic =
        modules['module_dynamic'] as Map<String, dynamic>? ?? const {};
    final moduleAuthor =
        modules['module_author'] as Map<String, dynamic>? ?? const {};
    final moduleStat =
        modules['module_stat'] as Map<String, dynamic>? ?? const {};
    final major = moduleDynamic['major'] as Map<String, dynamic>? ?? const {};
    final archive = major['archive'] as Map<String, dynamic>? ?? const {};
    final archiveStat = archive['stat'] as Map<String, dynamic>? ?? const {};

    final likeObj = moduleStat['like'];
    final bool liked = likeObj is Map && likeObj['status'] == true;
    final likeVal = Formatters.parseStatValue(
      likeObj ??
          moduleStat['like_count'] ??
          moduleStat['thumb_up'] ??
          archiveStat['like'],
    );
    final replyVal = Formatters.parseStatValue(
      moduleStat['reply'] ??
          moduleStat['comment'] ??
          moduleStat['comment_count'] ??
          archiveStat['reply'],
    );
    final forwardVal = Formatters.parseStatValue(
      moduleStat['forward'] ??
          moduleStat['share'] ??
          moduleStat['share_count'],
    );

    final rawAid = archive['aid'];
    final parsedAid = rawAid is num
        ? rawAid.toInt()
        : int.tryParse(rawAid?.toString() ?? '');

    return DynamicVideoItem(
      dynamicId: item['id_str']?.toString() ?? '',
      bvid: archive['bvid']?.toString() ?? '',
      aid: parsedAid,
      title: archive['title']?.toString() ?? '无标题',
      cover: archive['cover']?.toString() ?? '',
      authorName: moduleAuthor['name']?.toString() ?? '未知 UP 主',
      authorFace: moduleAuthor['face']?.toString() ?? '',
      authorMid: moduleAuthor['mid']?.toString() ?? '',
      publishTime: moduleAuthor['pub_time']?.toString() ?? '',
      viewCount: Formatters.formatCount(
        archiveStat['play'] ?? archiveStat['view'] ?? 0,
      ),
      danmakuCount: Formatters.formatCount(archiveStat['danmaku'] ?? 0),
      duration: archive['duration_text']?.toString() ?? '',
      likeCountNum: likeVal,
      isLiked: liked,
      commentCount: Formatters.formatCount(replyVal),
      forwardCount: Formatters.formatCount(forwardVal),
    );
  }
}

/// 关注分组
class FollowGroup {
  final int tagId;
  final String name;
  final int count;

  const FollowGroup({
    required this.tagId,
    required this.name,
    required this.count,
  });

  Map<String, dynamic> toCacheJson() {
    return {'tagid': tagId, 'name': name, 'count': count};
  }

  factory FollowGroup.fromJson(Map<String, dynamic> json) {
    return FollowGroup(
      tagId: (json['tagid'] as num?)?.toInt() ?? 0,
      name: json['name']?.toString() ?? '默认分组',
      count: (json['count'] as num?)?.toInt() ?? 0,
    );
  }
}

/// 通用视频卡片模型（用于搜索、收藏夹、UP 主空间、稍后再看、历史记录）
class VideoSummary {
  final String bvid;
  final int? aid;
  final int? cid;
  final String title;
  final String cover;
  final String author;
  final String? authorMid;
  final String viewCount;
  final String duration;
  final String? date;
  final int? progressSeconds;

  const VideoSummary({
    required this.bvid,
    this.aid,
    this.cid,
    required this.title,
    required this.cover,
    required this.author,
    this.authorMid,
    required this.viewCount,
    required this.duration,
    this.date,
    this.progressSeconds,
  });

  factory VideoSummary.fromSearchJson(Map<String, dynamic> item) {
    final pic = item['pic']?.toString() ?? '';
    return VideoSummary(
      bvid: item['bvid']?.toString() ?? '',
      aid: (item['aid'] as num?)?.toInt(),
      title: Formatters.stripHtmlTags(item['title']?.toString()),
      cover: Formatters.normalizeBiliImageUrl(pic),
      author: item['author']?.toString() ?? '未知 UP 主',
      authorMid: item['mid']?.toString(),
      viewCount: Formatters.formatCount(item['play']),
      duration: item['duration']?.toString() ?? '',
      date: Formatters.formatUnixDate(item['pubdate']),
    );
  }

  factory VideoSummary.fromFavoriteJson(Map<String, dynamic> item) {
    final cnt = item['cnt_info'] as Map<String, dynamic>? ?? const {};
    final upper = item['upper'] as Map<String, dynamic>? ?? const {};
    return VideoSummary(
      bvid: item['bvid']?.toString() ?? item['bv_id']?.toString() ?? '',
      aid: (item['id'] as num?)?.toInt(),
      title: item['title']?.toString() ?? '',
      cover: item['cover']?.toString() ?? '',
      author: upper['name']?.toString() ?? '',
      authorMid: upper['mid']?.toString(),
      viewCount: Formatters.formatCount(cnt['play']),
      duration: Formatters.formatSeconds((item['duration'] as num?)?.toInt() ?? 0),
      date: Formatters.formatUnixDate(item['pubtime']),
    );
  }

  factory VideoSummary.fromUpVideoJson(
    Map<String, dynamic> item, {
    required String authorName,
    required String authorMid,
  }) {
    return VideoSummary(
      bvid: item['bvid']?.toString() ?? '',
      aid: (item['aid'] as num?)?.toInt(),
      title: item['title']?.toString() ?? '',
      cover: item['pic']?.toString() ?? '',
      author: authorName,
      authorMid: authorMid,
      viewCount: Formatters.formatCount(item['play']),
      duration: item['length']?.toString() ?? '',
      date: Formatters.formatUnixDate(item['created']),
    );
  }

  factory VideoSummary.fromToViewJson(Map<String, dynamic> item) {
    final owner = item['owner'] as Map<String, dynamic>? ?? const {};
    final stat = item['stat'] as Map<String, dynamic>? ?? const {};
    return VideoSummary(
      bvid: item['bvid']?.toString() ?? '',
      aid: (item['aid'] as num?)?.toInt(),
      cid: (item['cid'] as num?)?.toInt(),
      title: item['title']?.toString() ?? '',
      cover: item['pic']?.toString() ?? '',
      author: owner['name']?.toString() ?? '',
      authorMid: owner['mid']?.toString(),
      viewCount: Formatters.formatCount(stat['view']),
      duration: Formatters.formatSeconds((item['duration'] as num?)?.toInt() ?? 0),
      date: Formatters.formatUnixDate(item['pubdate']),
      progressSeconds: (item['progress'] as num?)?.toInt(),
    );
  }

  factory VideoSummary.fromHistoryJson(Map<String, dynamic> item) {
    final history = item['history'] as Map<String, dynamic>? ?? const {};
    return VideoSummary(
      bvid: history['bvid']?.toString() ?? '',
      aid: (history['oid'] as num?)?.toInt(),
      cid: (history['cid'] as num?)?.toInt(),
      title: item['title']?.toString() ?? '',
      cover: item['cover']?.toString() ?? '',
      author: item['author_name']?.toString() ?? '',
      authorMid: item['author_mid']?.toString(),
      viewCount: item['progress'] != null && (item['progress'] as num) > 0
          ? '看到 ${Formatters.formatSeconds((item['progress'] as num).toInt())}'
          : '已看完',
      duration: Formatters.formatSeconds((item['duration'] as num?)?.toInt() ?? 0),
      date: Formatters.formatUnixDate(item['view_at']),
      progressSeconds: (item['progress'] as num?)?.toInt(),
    );
  }
}

/// 字幕轨道
class SubtitleTrack {
  final String lan;
  final String lanDoc;
  final String subtitleUrl;

  const SubtitleTrack({
    required this.lan,
    required this.lanDoc,
    required this.subtitleUrl,
  });

  factory SubtitleTrack.fromJson(Map<String, dynamic> json) {
    final rawUrl = json['subtitle_url']?.toString() ?? '';
    return SubtitleTrack(
      lan: json['lan']?.toString() ?? '',
      lanDoc: json['lan_doc']?.toString() ?? json['lan']?.toString() ?? '字幕',
      subtitleUrl: Formatters.normalizeBiliImageUrl(rawUrl),
    );
  }
}

/// 单条字幕
class SubtitleCue {
  final double from;
  final double to;
  final String content;

  const SubtitleCue({
    required this.from,
    required this.to,
    required this.content,
  });

  factory SubtitleCue.fromJson(Map<String, dynamic> json) {
    return SubtitleCue(
      from: (json['from'] as num?)?.toDouble() ?? 0,
      to: (json['to'] as num?)?.toDouble() ?? 0,
      content: json['content']?.toString() ?? '',
    );
  }
}

/// 评论项（只读精简展示）
class VideoComment {
  final int rpid;
  final String uname;
  final String avatar;
  final String content;
  final int likes;
  final String? date;
  final bool isPinned;

  const VideoComment({
    required this.rpid,
    required this.uname,
    required this.avatar,
    required this.content,
    required this.likes,
    this.date,
    this.isPinned = false,
  });

  factory VideoComment.fromJson(
    Map<String, dynamic> json, {
    bool isPinned = false,
  }) {
    final member = json['member'] as Map<String, dynamic>? ?? const {};
    final contentMap = json['content'] as Map<String, dynamic>? ?? const {};
    return VideoComment(
      rpid: (json['rpid'] as num?)?.toInt() ?? 0,
      uname: member['uname']?.toString() ?? '未知用户',
      avatar: member['avatar']?.toString() ?? '',
      content: contentMap['message']?.toString() ?? '',
      likes: (json['like'] as num?)?.toInt() ?? 0,
      date: Formatters.formatUnixDate(json['ctime']),
      isPinned: isPinned,
    );
  }
}
