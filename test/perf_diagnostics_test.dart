import 'package:flutter_test/flutter_test.dart';
import 'package:SimpleBili/core/perf_diagnostics.dart';

void main() {
  group('PerfDiagnostics', () {
    final diag = PerfDiagnostics.instance;

    setUp(() {
      diag.resetStats();
    });

    test('tracks in-flight requests, latency records, and image cache hit rate', () {
      final reqId = diag.startRequest();
      expect(diag.inFlightCount, 1);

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
  });
}
