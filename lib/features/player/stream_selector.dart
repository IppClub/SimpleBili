enum VideoCodecPreference {
  auto('自动优选'),
  hevc('HEVC'),
  av1('AV1'),
  avc('AVC');

  final String label;
  const VideoCodecPreference(this.label);
}

class SelectedVideoStream {
  final String url;
  final int qn;
  final int width;
  final int height;
  final String frameRate;
  final String codecLabel;
  final int bandwidth;

  const SelectedVideoStream({
    required this.url,
    required this.qn,
    required this.width,
    required this.height,
    required this.frameRate,
    required this.codecLabel,
    required this.bandwidth,
  });

  String get bitrateText {
    if (bandwidth <= 0) return '';
    if (bandwidth >= 1000000) {
      return '${(bandwidth / 1000000).toStringAsFixed(1)} Mbps';
    }
    return '${(bandwidth / 1000).round()} kbps';
  }

  String get summaryText {
    final parts = <String>[];
    if (width > 0 && height > 0) {
      parts.add('$width×$height');
    }
    if (frameRate.isNotEmpty) {
      parts.add('${frameRate}fps');
    }
    if (codecLabel.isNotEmpty) {
      parts.add(codecLabel);
    }
    if (bitrateText.isNotEmpty) {
      parts.add(bitrateText);
    }
    return parts.join(' · ');
  }
}

class SelectedAudioStream {
  final String url;
  final String label;
  final int bandwidth;

  const SelectedAudioStream({
    required this.url,
    required this.label,
    required this.bandwidth,
  });
}

/// DASH 音视频流优选与元信息解析器
class StreamSelector {
  /// 自动首播优先级：优先最高 SDR 安全清晰度（避免普通显示器默认选中杜比视界偏色），
  /// 同时在清晰度菜单中完整保留 HDR (125) / 杜比视界 (126) 供手动切换。
  static const List<int> _autoQualityPriority = [
    127, // 8K 超高清
    120, // 4K 超清
    116, // 1080P 60FPS
    112, // 1080P 高码率
    80, // 1080P
    74, // 720P 60FPS
    64, // 720P
    125, // HDR 真彩（仅当无上述 SDR 高清流时兜底）
    126, // 杜比视界
    32, // 480P
    16, // 360P
  ];

  static String qualityName(int qn) {
    const map = {
      127: '8K 超高清',
      126: '杜比视界',
      125: 'HDR 真彩',
      120: '4K 超清',
      116: '1080P 60FPS',
      112: '1080P 高码率',
      80: '1080P',
      74: '720P 60FPS',
      64: '720P',
      32: '480P',
      16: '360P',
    };
    return map[qn] ?? '${qn}P';
  }

  static String detectCodecLabel(Map<String, dynamic> stream) {
    final codecid = (stream['codecid'] as num?)?.toInt();
    final codecs = (stream['codecs'] ?? '').toString().toLowerCase();
    if (codecid == 12 || codecs.startsWith('hev') || codecs.startsWith('hvc')) {
      return 'HEVC';
    }
    if (codecid == 13 || codecs.startsWith('av01')) {
      return 'AV1';
    }
    if (codecid == 7 || codecs.startsWith('avc')) {
      return 'AVC';
    }
    return codecs.isNotEmpty ? codecs.toUpperCase() : 'UNKNOWN';
  }

  static String _formatFrameRate(dynamic raw) {
    if (raw == null) return '';
    final str = raw.toString().trim();
    if (str.isEmpty) return '';
    if (str.contains('/')) {
      final parts = str.split('/');
      if (parts.length == 2) {
        final numVal = double.tryParse(parts[0]);
        final denVal = double.tryParse(parts[1]);
        if (numVal != null && denVal != null && denVal > 0) {
          return (numVal / denVal).round().toString();
        }
      }
    }
    final parsed = double.tryParse(str);
    if (parsed != null && parsed > 0) {
      return parsed.round().toString();
    }
    return str;
  }

  static String? pickStreamUrl(Map<String, dynamic> stream) {
    final base = stream['base_url']?.toString() ?? stream['baseUrl']?.toString();
    if (base != null && base.isNotEmpty) return base;
    final backups =
        (stream['backup_url'] ?? stream['backupUrl']) as List<dynamic>?;
    if (backups != null && backups.isNotEmpty) {
      return backups.first?.toString();
    }
    return null;
  }

  /// 从可用清晰度列表中挑选默认最高且安全的清晰度
  static int pickBestDefaultQuality(
    List<Map<String, dynamic>> qualities, {
    int fallback = 80,
  }) {
    if (qualities.isEmpty) return fallback;
    final availableQns = qualities
        .map((q) => (q['qn'] as num?)?.toInt())
        .whereType<int>()
        .toSet();
    for (final qn in _autoQualityPriority) {
      if (availableQns.contains(qn)) return qn;
    }
    return (qualities.first['qn'] as num?)?.toInt() ?? fallback;
  }

  static int _codecScore(
    String codecLabel, {
    required bool isMobile,
    required VideoCodecPreference preference,
  }) {
    if (preference != VideoCodecPreference.auto) {
      if (preference.label == codecLabel) return 100;
    }
    if (isMobile) {
      return switch (codecLabel) {
        'AVC' => 30,
        'HEVC' => 20,
        'AV1' => 10,
        _ => 0,
      };
    }
    // 桌面端：HEVC 硬解普及且高码率锐度优秀 > AV1 > AVC
    return switch (codecLabel) {
      'HEVC' => 30,
      'AV1' => 20,
      'AVC' => 10,
      _ => 0,
    };
  }

  /// 在指定清晰度下按编码优先级 + 最高码率选出最佳视频流
  static SelectedVideoStream? selectVideoStream(
    Map<String, dynamic> playUrlInfo, {
    required int targetQn,
    required bool isMobile,
    VideoCodecPreference codecPreference = VideoCodecPreference.auto,
  }) {
    if (playUrlInfo['dash'] is Map) {
      final dash = playUrlInfo['dash'] as Map<String, dynamic>;
      final videos = (dash['video'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .toList();
      if (videos.isEmpty) return null;

      final matchQn = videos
          .where((v) => (v['id'] as num?)?.toInt() == targetQn)
          .toList();
      final candidates = List<Map<String, dynamic>>.from(
        matchQn.isNotEmpty ? matchQn : videos,
      );

      candidates.sort((a, b) {
        final scoreA = _codecScore(
          detectCodecLabel(a),
          isMobile: isMobile,
          preference: codecPreference,
        );
        final scoreB = _codecScore(
          detectCodecLabel(b),
          isMobile: isMobile,
          preference: codecPreference,
        );
        if (scoreB != scoreA) return scoreB.compareTo(scoreA);
        final bwA = (a['bandwidth'] as num?)?.toInt() ?? 0;
        final bwB = (b['bandwidth'] as num?)?.toInt() ?? 0;
        return bwB.compareTo(bwA);
      });

      for (final stream in candidates) {
        final url = pickStreamUrl(stream);
        if (url != null && url.isNotEmpty) {
          return SelectedVideoStream(
            url: url,
            qn: (stream['id'] as num?)?.toInt() ?? targetQn,
            width: (stream['width'] as num?)?.toInt() ?? 0,
            height: (stream['height'] as num?)?.toInt() ?? 0,
            frameRate: _formatFrameRate(
              stream['frameRate'] ?? stream['frame_rate'],
            ),
            codecLabel: detectCodecLabel(stream),
            bandwidth: (stream['bandwidth'] as num?)?.toInt() ?? 0,
          );
        }
      }
      return null;
    }

    if (playUrlInfo['durl'] is List &&
        (playUrlInfo['durl'] as List).isNotEmpty) {
      final first = playUrlInfo['durl'][0];
      final url = first is Map ? first['url']?.toString() : null;
      if (url != null && url.isNotEmpty) {
        return SelectedVideoStream(
          url: url,
          qn: targetQn,
          width: 0,
          height: 0,
          frameRate: '',
          codecLabel: 'MP4/FLV',
          bandwidth: 0,
        );
      }
    }
    return null;
  }

  /// 选择最高音质音轨（FLAC 无损 > 杜比全景声 > 最高码率音频）
  static SelectedAudioStream? selectAudioStream(
    Map<String, dynamic> playUrlInfo,
  ) {
    if (playUrlInfo['dash'] is! Map) return null;
    final dash = playUrlInfo['dash'] as Map<String, dynamic>;

    final flacAudio = dash['flac']?['audio'];
    if (flacAudio is Map<String, dynamic>) {
      final url = pickStreamUrl(flacAudio);
      if (url != null && url.isNotEmpty) {
        return SelectedAudioStream(
          url: url,
          label: 'FLAC 无损音频',
          bandwidth: (flacAudio['bandwidth'] as num?)?.toInt() ?? 0,
        );
      }
    }

    final dolbyAudio = dash['dolby']?['audio'] as List<dynamic>?;
    if (dolbyAudio != null &&
        dolbyAudio.isNotEmpty &&
        dolbyAudio.first is Map<String, dynamic>) {
      final first = dolbyAudio.first as Map<String, dynamic>;
      final url = pickStreamUrl(first);
      if (url != null && url.isNotEmpty) {
        return SelectedAudioStream(
          url: url,
          label: '杜比全景声',
          bandwidth: (first['bandwidth'] as num?)?.toInt() ?? 0,
        );
      }
    }

    final audios = (dash['audio'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .toList();
    if (audios.isEmpty) return null;

    audios.sort(
      (a, b) => ((b['bandwidth'] as num?)?.toInt() ?? 0).compareTo(
        (a['bandwidth'] as num?)?.toInt() ?? 0,
      ),
    );
    for (final audio in audios) {
      final url = pickStreamUrl(audio);
      if (url != null && url.isNotEmpty) {
        final bw = (audio['bandwidth'] as num?)?.toInt() ?? 0;
        final kbps = bw > 0 ? '${(bw / 1000).round()} kbps' : '标准音频';
        return SelectedAudioStream(
          url: url,
          label: kbps,
          bandwidth: bw,
        );
      }
    }
    return null;
  }

  /// 提取各清晰度选项及其对应的最佳流元信息（用于清晰度菜单透明展示）
  static List<Map<String, dynamic>> extractQualitiesWithMeta(
    Map<String, dynamic> playInfo, {
    required bool isMobile,
    VideoCodecPreference codecPreference = VideoCodecPreference.auto,
  }) {
    final dash = playInfo['dash'];
    if (dash is! Map) return const [];
    final videos = (dash['video'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .toList();
    final seen = <int>{};
    final qns = <int>[];
    for (final v in videos) {
      final id = (v['id'] as num?)?.toInt();
      if (id != null && seen.add(id)) {
        qns.add(id);
      }
    }
    qns.sort((a, b) => b.compareTo(a));

    return qns.map((qn) {
      final selected = selectVideoStream(
        playInfo,
        targetQn: qn,
        isMobile: isMobile,
        codecPreference: codecPreference,
      );
      return <String, dynamic>{
        'qn': qn,
        'desc': qualityName(qn),
        'meta': selected?.summaryText ?? '',
      };
    }).toList();
  }
}
