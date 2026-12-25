import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:SimpleBili/shared/image_cache_manager.dart';

void main() {
  group('ImageCacheManager LRU', () {
    final manager = ImageCacheManager.instance;

    setUp(() {
      manager.clearMemory();
      manager.maxMemoryBytes = 10;
    });

    tearDown(() {
      manager.clearMemory();
      manager.maxMemoryBytes = 25 * 1024 * 1024;
    });

    test('evicts least recently used entry when exceeding maxMemoryBytes', () {
      manager.put('a', Uint8List(4));
      manager.put('b', Uint8List(4));
      // 访问 a，使其变为最近使用
      expect(manager.get('a'), isNotNull);
      // 放入 c(4B)，总计 12B > 10B，应驱逐 b 而保留 a 和 c
      manager.put('c', Uint8List(4));

      expect(manager.get('b'), isNull);
      expect(manager.get('a'), isNotNull);
      expect(manager.get('c'), isNotNull);
      expect(manager.currentBytes, 8);
    });
  });
}
