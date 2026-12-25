import 'package:flutter_test/flutter_test.dart';
import 'package:SimpleBili/core/models.dart';

void main() {
  group('DynamicVideoItem like state', () {
    test('parses module_stat.like.status and supports optimistic copyWith', () {
      final item = DynamicVideoItem.fromJson({
        'id_str': '99999',
        'modules': {
          'module_author': {'name': '测试UP', 'mid': 123, 'pub_time': '刚刚'},
          'module_stat': {
            'like': {'count': 10, 'status': true},
            'comment': {'count': 2},
            'forward': {'count': 1},
          },
          'module_dynamic': {
            'major': {
              'archive': {
                'aid': 888,
                'bvid': 'BV1xx411c7mD',
                'title': '测试视频',
                'cover': 'https://i0.hdslb.com/a.jpg',
                'duration_text': '05:20',
                'stat': {'play': '1200', 'danmaku': '30'},
              },
            },
          },
        },
      });

      expect(item.aid, 888);
      expect(item.isLiked, isTrue);
      expect(item.likeCountNum, 10);

      final unliked = item.copyWith(isLiked: false, likeCountNum: 9);
      expect(unliked.isLiked, isFalse);
      expect(unliked.likeCount, '9');
    });
  });
}
