import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:SimpleBili/core/bili_client.dart';
import 'package:SimpleBili/core/http_adapter_config.dart';
import 'package:SimpleBili/core/watch_progress_store.dart';

void main() {
  group('BiliClient utilities', () {
    test('parseCookieMap and serializeCookieMap round-trip cleanly', () {
      final parsed = BiliClient.parseCookieMap(
        'SESSDATA=abc%3D123; bili_jct=xyz; DedeUserID=42; invalid',
      );
      expect(parsed['SESSDATA'], 'abc%3D123');
      expect(parsed['bili_jct'], 'xyz');
      expect(parsed['DedeUserID'], '42');
      expect(parsed.containsKey('invalid'), isFalse);

      final serialized = BiliClient.serializeCookieMap(parsed);
      expect(serialized, contains('SESSDATA=abc%3D123'));
      expect(serialized, contains('bili_jct=xyz'));
    });

    test('generateCorrespondPath outputs 256-char RSA-OAEP hex string', () {
      final path = BiliClient.generateCorrespondPath(1700000000000);
      expect(path.length, 256);
      expect(RegExp(r'^[0-9a-f]{256}$').hasMatch(path), isTrue);
    });

    test('isBiliDirectHost matches Bilibili API/CDN hosts only', () {
      expect(isBiliDirectHost('api.bilibili.com'), isTrue);
      expect(isBiliDirectHost('passport.bilibili.com'), isTrue);
      expect(isBiliDirectHost('i0.hdslb.com'), isTrue);
      expect(isBiliDirectHost('upos-sz-mirrorcos.bilivideo.com'), isTrue);
      expect(isBiliDirectHost('google.com'), isFalse);
      expect(isBiliDirectHost('notbilibili.com'), isFalse);
    });
  });

  group('WatchProgressStore', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    test('saves, reads, and clears progress near completion', () async {
      await WatchProgressStore.saveProgressSeconds(
        bvid: 'BV1xx411c7mD',
        cid: 1001,
        positionSeconds: 120,
        durationSeconds: 600,
      );
      expect(
        await WatchProgressStore.getProgressSeconds('BV1xx411c7mD', 1001),
        120,
      );

      // 播完接近结尾时自动清除断点
      await WatchProgressStore.saveProgressSeconds(
        bvid: 'BV1xx411c7mD',
        cid: 1001,
        positionSeconds: 598,
        durationSeconds: 600,
      );
      expect(
        await WatchProgressStore.getProgressSeconds('BV1xx411c7mD', 1001),
        isNull,
      );
    });
  });
}
