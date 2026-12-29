import 'dart:async';
import 'dart:collection';
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:shared_preferences/shared_preferences.dart';

class InFlightRequest {
  final String path;
  final DateTime startedAt;

  const InFlightRequest({required this.path, required this.startedAt});
}

class NetworkRequestRecord {
  final String path;
  final int durationMs;
  final int? statusCode;
  final bool ok;
  final int retries;
  final String? errorSummary;
  final DateTime timestamp;

  const NetworkRequestRecord({
    required this.path,
    required this.durationMs,
    this.statusCode,
    required this.ok,
    this.retries = 0,
    this.errorSummary,
    required this.timestamp,
  });
}

/// 轻量级性能与网络诊断中心（默认关闭，关闭时不注册帧回调，零开销）
class PerfDiagnostics extends ChangeNotifier {
  static final PerfDiagnostics instance = PerfDiagnostics._();
  static const String _prefKey = 'simple_bili_perf_hud_enabled';
  static const int _maxRecords = 15;

  PerfDiagnostics._();

  bool _enabled = false;
  bool get enabled => _enabled;

  // 渲染指标
  double _fps = 60.0;
  double _lastFrameMs = 0.0;
  double _lastBuildMs = 0.0;
  double _lastRasterMs = 0.0;
  double _peakFrameMs = 0.0;
  int _jankCount = 0;
  DateTime _peakWindowStart = DateTime.now();
  DateTime _lastNotify = DateTime.fromMillisecondsSinceEpoch(0);

  double get fps => _fps;
  double get lastFrameMs => _lastFrameMs;
  double get lastBuildMs => _lastBuildMs;
  double get lastRasterMs => _lastRasterMs;
  double get peakFrameMs => _peakFrameMs;
  int get jankCount => _jankCount;

  // 网络指标
  final ListQueue<NetworkRequestRecord> _records = ListQueue<NetworkRequestRecord>();
  final Map<int, InFlightRequest> _inFlight = {};
  Timer? _inFlightTicker;

  List<NetworkRequestRecord> get recentRequests =>
      _records.toList().reversed.toList();
  List<InFlightRequest> get inFlightRequests => _inFlight.values.toList();
  int get inFlightCount => _inFlight.length;

  int get longestInFlightMs {
    if (_inFlight.isEmpty) return 0;
    final now = DateTime.now();
    int maxMs = 0;
    for (final entry in _inFlight.values) {
      final diff = now.difference(entry.startedAt).inMilliseconds;
      if (diff > maxMs) maxMs = diff;
    }
    return maxMs;
  }

  NetworkRequestRecord? get latestRequest =>
      _records.isEmpty ? null : _records.last;

  // 图片缓存命中统计
  int _imageHits = 0;
  int _imageMisses = 0;
  int get imageHits => _imageHits;
  int get imageMisses => _imageMisses;
  double get imageHitRate {
    final total = _imageHits + _imageMisses;
    if (total == 0) return 0;
    return (_imageHits / total) * 100.0;
  }

  Future<void> init() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getBool(_prefKey) ?? false;
      if (saved != _enabled) {
        await setEnabled(saved, persist: false);
      }
    } catch (_) {}
  }

  Future<void> setEnabled(bool value, {bool persist = true}) async {
    if (_enabled == value) return;
    _enabled = value;
    if (_enabled) {
      SchedulerBinding.instance.addTimingsCallback(_onTimings);
      _ensureTickerState();
    } else {
      SchedulerBinding.instance.removeTimingsCallback(_onTimings);
      _inFlightTicker?.cancel();
      _inFlightTicker = null;
    }
    notifyListeners();

    if (persist) {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setBool(_prefKey, value);
      } catch (_) {}
    }
  }

  Future<void> toggle() => setEnabled(!_enabled);

  void _onTimings(List<FrameTiming> timings) {
    if (!_enabled || timings.isEmpty) return;

    final now = DateTime.now();
    if (now.difference(_peakWindowStart).inSeconds >= 5) {
      _peakWindowStart = now;
      _peakFrameMs = 0.0;
    }

    double sumMs = 0;
    for (final t in timings) {
      final buildMs = t.buildDuration.inMicroseconds / 1000.0;
      final rasterMs = t.rasterDuration.inMicroseconds / 1000.0;
      final totalMs = t.totalSpan.inMicroseconds / 1000.0;
      _lastBuildMs = buildMs;
      _lastRasterMs = rasterMs;
      _lastFrameMs = totalMs;
      if (totalMs > _peakFrameMs) _peakFrameMs = totalMs;
      if (totalMs > 33.4) _jankCount++;
      sumMs += totalMs < 16.67 ? 16.67 : totalMs;
    }

    final avgFrameMs = sumMs / timings.length;
    final instantFps = (1000.0 / avgFrameMs).clamp(1.0, 120.0);
    _fps = _fps * 0.65 + instantFps * 0.35;

    if (now.difference(_lastNotify).inMilliseconds >= 250) {
      _lastNotify = now;
      notifyListeners();
    }
  }

  int startRequest([String path = '']) {
    final id = DateTime.now().microsecondsSinceEpoch ^ _inFlight.length;
    _inFlight[id] = InFlightRequest(
      path: _shortenPath(path),
      startedAt: DateTime.now(),
    );
    _ensureTickerState();
    if (_enabled) notifyListeners();
    return id;
  }

  void finishRequest(
    int? requestId, {
    required String path,
    int? statusCode,
    required bool ok,
    int retries = 0,
    String? errorSummary,
  }) {
    final entry = requestId != null ? _inFlight.remove(requestId) : null;
    final durationMs = entry != null
        ? DateTime.now().difference(entry.startedAt).inMilliseconds
        : 0;

    _records.addLast(
      NetworkRequestRecord(
        path: _shortenPath(path),
        durationMs: durationMs,
        statusCode: statusCode,
        ok: ok,
        retries: retries,
        errorSummary: errorSummary,
        timestamp: DateTime.now(),
      ),
    );
    while (_records.length > _maxRecords) {
      _records.removeFirst();
    }
    _ensureTickerState();
    if (_enabled) notifyListeners();
  }

  void recordImageHit() {
    _imageHits++;
  }

  void recordImageMiss() {
    _imageMisses++;
  }

  void resetStats() {
    _records.clear();
    _jankCount = 0;
    _peakFrameMs = 0;
    _imageHits = 0;
    _imageMisses = 0;
    notifyListeners();
  }

  void _ensureTickerState() {
    if (!_enabled || _inFlight.isEmpty) {
      _inFlightTicker?.cancel();
      _inFlightTicker = null;
      return;
    }
    _inFlightTicker ??= Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (!_enabled || _inFlight.isEmpty) {
        _inFlightTicker?.cancel();
        _inFlightTicker = null;
        return;
      }
      notifyListeners();
    });
  }

  static String _shortenPath(String raw) {
    final uri = Uri.tryParse(raw);
    if (uri != null && uri.path.isNotEmpty) {
      return uri.path;
    }
    return raw;
  }
}
