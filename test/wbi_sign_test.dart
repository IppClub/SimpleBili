import 'package:flutter_test/flutter_test.dart';
import 'package:SimpleBili/core/wbi_sign.dart';

void main() {
  group('WbiSign', () {
    const imgKey = '7cd084941338484aae1ad9425b84077c';
    const subKey = '4932caff0ff746eab6f01bf08b70ac45';

    test('getMixinKey generates expected 32-char key', () {
      final mixinKey = WbiSign.getMixinKey(imgKey, subKey);
      expect(mixinKey.length, 32);
      expect(mixinKey, 'ea1db124af3c7062474693fa704f4ff8');
    });

    test('sign adds wts and 32-char md5 w_rid while keeping original params', () {
      final signed = WbiSign.sign(
        {'bvid': 'BV1xx411c7mD', 'cid': '12345', 'note': "hello!'()*world"},
        imgKey,
        subKey,
      );

      expect(signed['bvid'], 'BV1xx411c7mD');
      expect(signed['cid'], '12345');
      expect(signed['wts'], isA<String>());
      expect(int.tryParse(signed['wts'] as String), isNotNull);
      expect(signed['w_rid'], isA<String>());
      expect((signed['w_rid'] as String).length, 32);
      expect(
        RegExp(r'^[0-9a-f]{32}$').hasMatch(signed['w_rid'] as String),
        isTrue,
      );
    });
  });
}
