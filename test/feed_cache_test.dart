import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:SimpleBili/core/models.dart';
import 'package:SimpleBili/features/feed/feed_cache.dart';

void main() {
  group('FeedCache', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    test('saves, loads, and clears cached feed items and follow groups', () async {
      const item = DynamicVideoItem(
        dynamicId: '10001',
        bvid: 'BV1xx411c7mD',
        aid: 42,
        title: '缓存测试视频',
        cover: 'https://i0.hdslb.com/cover.jpg',
        authorName: '测试UP',
        authorFace: 'https://i0.hdslb.com/face.jpg',
        authorMid: '12345',
        publishTime: '1小时前',
        viewCount: '1.2万',
        danmakuCount: '34',
        duration: '08:15',
        likeCountNum: 99,
        isLiked: true,
        commentCount: '12',
        forwardCount: '3',
      );
      const group = FollowGroup(tagId: 7, name: '技术学习', count: 15);

      await FeedCache.saveItems([item]);
      await FeedCache.saveGroups([group]);

      final loaded = await FeedCache.load();
      expect(loaded.items.length, 1);
      expect(loaded.items.first.bvid, 'BV1xx411c7mD');
      expect(loaded.items.first.isLiked, isTrue);
      expect(loaded.items.first.likeCountNum, 99);
      expect(loaded.groups.length, 1);
      expect(loaded.groups.first.name, '技术学习');

      await FeedCache.clear();
      final cleared = await FeedCache.load();
      expect(cleared.items, isEmpty);
      expect(cleared.groups, isEmpty);
    });
  });
}
