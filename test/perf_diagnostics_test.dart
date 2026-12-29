import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:SimpleBili/core/perf_diagnostics.dart';
import 'package:SimpleBili/shared/perf_overlay.dart';

void main() {
  group('PerfDiagnostics', () {
    final diag = PerfDiagnostics.instance;

    setUp(() async {
      await diag.setEnabled(false, persist: false);
      diag.resetStats();
    });

    tearDown(() async {
      await diag.setEnabled(false, persist: false);
      diag.resetStats();
    });

    test('tracks in-flight requests, latency records, and image cache hit rate', () {
      final reqId = diag.startRequest('/x/web-interface/nav');
      expect(diag.inFlightCount, 1);
      expect(diag.inFlightRequests.first.path, '/x/web-interface/nav');

      diag.finishRequest(
        reqId,
        path: 'https://api.bilibili.com/x/web-interface/nav',
        statusCode: 200,
        ok: true,
      );

      expect(diag.inFlightCount, 0);
      expect(diag.latestRequest, isNotNull);
      expect(diag.latestRequest!.path, '/x/web-interface/nav');
      expect(diag.latestRequest!.ok, isTrue);

      diag.recordImageHit();
      diag.recordImageHit();
      diag.recordImageMiss();
      expect(diag.imageHitRate, closeTo(66.67, 0.1));

      diag.resetStats();
      expect(diag.recentRequests, isEmpty);
      expect(diag.imageHitRate, 0);
    });

    testWidgets('PerfOverlayHost opens detail panel when mounted in MaterialApp.builder', (tester) async {
      await diag.setEnabled(true, persist: false);
      final reqId = diag.startRequest('/x/polymer/web-dynamic/v1/feed/all');
      diag.finishRequest(
        reqId,
        path: '/x/polymer/web-dynamic/v1/feed/all',
        ok: false,
        errorSummary: 'DioException [receive timeout]',
      );

      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) =>
              PerfOverlayHost(child: child ?? const SizedBox.shrink()),
          home: const Scaffold(body: Center(child: Text('Home'))),
        ),
      );
      await tester.pump();

      expect(find.text('API 失败'), findsOneWidget);
      expect(find.text('性能与网络诊断'), findsNothing);

      // 点击浮窗胶囊，展开详情面板（不依赖 Navigator）
      await tester.tap(find.text('API 失败'));
      await tester.pump();

      expect(find.text('性能与网络诊断'), findsOneWidget);
      expect(find.text('/x/polymer/web-dynamic/v1/feed/all'), findsOneWidget);
      expect(find.text('DioException [receive timeout]'), findsOneWidget);

      // 点击收起按钮
      await tester.tap(find.byKey(const Key('perf_close_panel')));
      await tester.pump();

      expect(find.text('性能与网络诊断'), findsNothing);
    });
  });
}
