import 'package:flutter_test/flutter_test.dart';
import 'package:SimpleBili/features/player/stream_selector.dart';

void main() {
  group('StreamSelector', () {
    final samplePlayInfo = <String, dynamic>{
      'dash': {
        'video': [
          {
            'id': 126,
            'codecid': 12,
            'codecs': 'hev1.1.6.L150.90',
            'width': 3840,
            'height': 2160,
            'frameRate': '60.000',
            'bandwidth': 16000000,
            'baseUrl': 'https://cdn/dv_4k',
          },
          {
            'id': 120,
            'codecid': 7,
            'codecs': 'avc1.640033',
            'width': 3840,
            'height': 2160,
            'frameRate': '60/1',
            'bandwidth': 12000000,
            'baseUrl': 'https://cdn/4k_avc',
          },
          {
            'id': 120,
            'codecid': 12,
            'codecs': 'hev1.1.6.L150.90',
            'width': 3840,
            'height': 2160,
            'frameRate': '60/1',
            'bandwidth': 11000000,
            'baseUrl': 'https://cdn/4k_hevc_low',
          },
          {
            'id': 120,
            'codecid': 12,
            'codecs': 'hev1.1.6.L150.90',
            'width': 3840,
            'height': 2160,
            'frameRate': '60/1',
            'bandwidth': 14500000,
            'baseUrl': 'https://cdn/4k_hevc_high',
          },
          {
            'id': 120,
            'codecid': 13,
            'codecs': 'av01.0.12M.08',
            'width': 3840,
            'height': 2160,
            'frameRate': '60/1',
            'bandwidth': 9500000,
            'baseUrl': 'https://cdn/4k_av1',
          },
        ],
        'audio': [
          {'bandwidth': 64000, 'baseUrl': 'https://cdn/audio_64k'},
          {'bandwidth': 192000, 'baseUrl': 'https://cdn/audio_192k'},
        ],
        'flac': {
          'audio': {'bandwidth': 960000, 'baseUrl': 'https://cdn/audio_flac'},
        },
      },
    };

    test('pickBestDefaultQuality prefers SDR-safe 4K (120) over Dolby Vision (126)', () {
      final qualities = StreamSelector.extractQualitiesWithMeta(
        samplePlayInfo,
        isMobile: false,
      );
      expect(qualities.map((q) => q['qn']).toList(), [126, 120]);
      expect(StreamSelector.pickBestDefaultQuality(qualities), 120);
    });

    test('desktop auto selects highest-bitrate HEVC stream over AVC/AV1', () {
      final video = StreamSelector.selectVideoStream(
        samplePlayInfo,
        targetQn: 120,
        isMobile: false,
      );
      expect(video, isNotNull);
      expect(video!.url, 'https://cdn/4k_hevc_high');
      expect(video.codecLabel, 'HEVC');
      expect(video.summaryText, '3840×2160 · 60fps · HEVC · 14.5 Mbps');
    });

    test('manual codec preference switches to AV1 cleanly', () {
      final video = StreamSelector.selectVideoStream(
        samplePlayInfo,
        targetQn: 120,
        isMobile: false,
        codecPreference: VideoCodecPreference.av1,
      );
      expect(video?.url, 'https://cdn/4k_av1');
      expect(video?.codecLabel, 'AV1');
    });

    test('selectAudioStream prefers FLAC lossless when available', () {
      final audio = StreamSelector.selectAudioStream(samplePlayInfo);
      expect(audio?.url, 'https://cdn/audio_flac');
      expect(audio?.label, 'FLAC 无损音频');
    });
  });
}
