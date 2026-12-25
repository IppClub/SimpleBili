import 'package:flutter_test/flutter_test.dart';
import 'package:SimpleBili/core/formatters.dart';

void main() {
  group('Formatters', () {
    test('formatCount handles ints, strings, non-numeric values safely', () {
      expect(Formatters.formatCount(null), '0');
      expect(Formatters.formatCount(520), '520');
      expect(Formatters.formatCount(12345), '1.2万');
      expect(Formatters.formatCount('150000000'), '1.5亿');
      expect(Formatters.formatCount('--'), '--');
      expect(Formatters.formatCount(''), '0');
    });

    test('formatSeconds and formatDuration support mm:ss and hh:mm:ss', () {
      expect(Formatters.formatSeconds(-5), '00:00');
      expect(Formatters.formatSeconds(65), '01:05');
      expect(Formatters.formatSeconds(3661), '01:01:01');
      expect(Formatters.formatDuration(const Duration(minutes: 12, seconds: 3)), '12:03');
    });

    test('extractBvid extracts BV id from raw id and URLs', () {
      expect(Formatters.extractBvid('BV1xx411c7mD'), 'BV1xx411c7mD');
      expect(
        Formatters.extractBvid('https://www.bilibili.com/video/BV1GJ411x7h7/?p=2'),
        'BV1GJ411x7h7',
      );
      expect(Formatters.extractBvid('Flutter 教程'), isNull);
    });

    test('normalizeBiliImageUrl adds https and CDN resize params', () {
      expect(
        Formatters.normalizeBiliImageUrl(
          '//i0.hdslb.com/bfs/archive/abc.jpg',
          width: 480,
          height: 270,
        ),
        'https://i0.hdslb.com/bfs/archive/abc.jpg@480w_270h_1c.webp',
      );
      expect(
        Formatters.normalizeBiliImageUrl(
          'http://i1.hdslb.com/bfs/face/xyz.jpg@100w.webp',
          width: 96,
          height: 96,
        ),
        'https://i1.hdslb.com/bfs/face/xyz.jpg@100w.webp',
      );
      expect(Formatters.normalizeBiliImageUrl(''), '');
    });

    test('safePreview never throws on short strings', () {
      expect(Formatters.safePreview(null), 'null');
      expect(Formatters.safePreview('short', 80), 'short');
      expect(Formatters.safePreview('abcdefghij', 5), 'abcde...');
    });

    test('stripHtmlTags removes search highlight tags and entities', () {
      expect(
        Formatters.stripHtmlTags('<em class="keyword">Flutter</em> &amp; Dart'),
        'Flutter & Dart',
      );
    });
  });
}
