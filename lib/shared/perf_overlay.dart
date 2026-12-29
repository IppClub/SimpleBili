import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/perf_diagnostics.dart';

/// 全局可开关的性能/网络诊断悬浮胶囊（关闭时零渲染开销）
/// 详情面板直接渲染在同一 Stack 内，不依赖 Navigator（可安全挂在 MaterialApp.builder 中）
class PerfOverlayHost extends StatefulWidget {
  final Widget child;

  const PerfOverlayHost({super.key, required this.child});

  @override
  State<PerfOverlayHost> createState() => _PerfOverlayHostState();
}

class _PerfOverlayHostState extends State<PerfOverlayHost> {
  bool _expanded = false;
  bool _copied = false;

  void _toggleExpanded() {
    setState(() {
      _expanded = !_expanded;
      _copied = false;
    });
  }

  void _closePanel() {
    if (!_expanded) return;
    setState(() {
      _expanded = false;
      _copied = false;
    });
  }

  Future<void> _copyReport(PerfDiagnostics d) async {
    final buf = StringBuffer();
    buf.writeln(
      'UI: ${d.fps.toStringAsFixed(0)} FPS | Build ${d.lastBuildMs.toStringAsFixed(1)}ms | '
      'Raster ${d.lastRasterMs.toStringAsFixed(1)}ms | 5sPeak ${d.peakFrameMs.toStringAsFixed(1)}ms | '
      'Jank ${d.jankCount} | ImgHit ${d.imageHitRate.toStringAsFixed(0)}%',
    );
    final now = DateTime.now();
    if (d.inFlightRequests.isNotEmpty) {
      buf.writeln('In-Flight (${d.inFlightRequests.length}):');
      for (final req in d.inFlightRequests) {
        final ms = now.difference(req.startedAt).inMilliseconds;
        buf.writeln('  - ${req.path} (${ms}ms...)');
      }
    }
    buf.writeln('Recent Requests (${d.recentRequests.length}):');
    for (final r in d.recentRequests) {
      final status = r.ok ? 'OK' : 'FAIL';
      final code = r.statusCode != null ? ' HTTP ${r.statusCode}' : '';
      final retry = r.retries > 0 ? ' retry=${r.retries}' : '';
      final err = (!r.ok && r.errorSummary != null && r.errorSummary!.isNotEmpty)
          ? ' | ${r.errorSummary}'
          : '';
      buf.writeln('  - [$status$code$retry] ${r.path} ${r.durationMs}ms$err');
    }
    await Clipboard.setData(ClipboardData(text: buf.toString()));
    if (!mounted) return;
    setState(() => _copied = true);
    Future<void>.delayed(const Duration(seconds: 2), () {
      if (mounted && _copied) {
        setState(() => _copied = false);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: PerfDiagnostics.instance,
      builder: (context, _) {
        final diag = PerfDiagnostics.instance;
        if (!diag.enabled) {
          _expanded = false;
          return widget.child;
        }

        return Stack(
          children: [
            widget.child,
            if (_expanded) ...[
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _closePanel,
                  child: Container(color: Colors.black54),
                ),
              ),
              Positioned(
                left: 12,
                right: 12,
                bottom: 54,
                child: SafeArea(
                  child: Align(
                    alignment: Alignment.bottomRight,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: 560,
                        maxHeight: MediaQuery.sizeOf(context).height * 0.72,
                      ),
                      child: _PerfDetailPanel(
                        diag: diag,
                        copied: _copied,
                        onCopy: () => _copyReport(diag),
                        onClosePanel: _closePanel,
                        onDisableHud: () {
                          _expanded = false;
                          diag.setEnabled(false);
                        },
                      ),
                    ),
                  ),
                ),
              ),
            ],
            Positioned(
              right: 12,
              bottom: 14,
              child: SafeArea(
                child: _PerfHudPill(
                  diag: diag,
                  expanded: _expanded,
                  onTap: _toggleExpanded,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _PerfHudPill extends StatelessWidget {
  final PerfDiagnostics diag;
  final bool expanded;
  final VoidCallback onTap;

  const _PerfHudPill({
    required this.diag,
    required this.expanded,
    required this.onTap,
  });

  Color _uiHealthColor() {
    if (diag.peakFrameMs >= 60 || diag.fps < 35) return Colors.redAccent;
    if (diag.peakFrameMs >= 33 || diag.fps < 50) return Colors.amberAccent;
    return const Color(0xFF4ADE80);
  }

  Color _netHealthColor() {
    if (diag.inFlightCount > 0) {
      final waitMs = diag.longestInFlightMs;
      if (waitMs >= 2000) return Colors.redAccent;
      if (waitMs >= 800) return Colors.amberAccent;
      return const Color(0xFF38BDF8);
    }
    final last = diag.latestRequest;
    if (last == null) return Colors.white54;
    if (!last.ok || last.durationMs >= 1500) return Colors.redAccent;
    if (last.durationMs >= 600) return Colors.amberAccent;
    return const Color(0xFF4ADE80);
  }

  String _netLabel() {
    if (diag.inFlightCount > 0) {
      final sec = (diag.longestInFlightMs / 1000.0).toStringAsFixed(1);
      return '请求中 ${sec}s';
    }
    final last = diag.latestRequest;
    if (last == null) return 'API 空闲';
    if (!last.ok) return 'API 失败';
    return 'API ${last.durationMs}ms';
  }

  @override
  Widget build(BuildContext context) {
    final uiColor = _uiHealthColor();
    final netColor = _netHealthColor();
    final fpsInt = diag.fps.round();
    final frameMs = diag.lastFrameMs.round();

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: const Color(0xDD111216),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: expanded
                  ? const Color(0xFFFB7299)
                  : Colors.white.withValues(alpha: 0.16),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.4),
                blurRadius: 8,
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _dot(uiColor),
              const SizedBox(width: 5),
              Text(
                '$fpsInt FPS (${frameMs}ms)',
                style: TextStyle(
                  color: uiColor,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 7),
                child: Text(
                  '|',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.25),
                    fontSize: 11,
                  ),
                ),
              ),
              _dot(netColor),
              const SizedBox(width: 5),
              Text(
                _netLabel(),
                style: TextStyle(
                  color: netColor,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _dot(Color color) {
    return Container(
      width: 6,
      height: 6,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }
}

class _PerfDetailPanel extends StatelessWidget {
  final PerfDiagnostics diag;
  final bool copied;
  final VoidCallback onCopy;
  final VoidCallback onClosePanel;
  final VoidCallback onDisableHud;

  const _PerfDetailPanel({
    required this.diag,
    required this.copied,
    required this.onCopy,
    required this.onClosePanel,
    required this.onDisableHud,
  });

  @override
  Widget build(BuildContext context) {
    final inFlight = diag.inFlightRequests;
    final requests = diag.recentRequests;
    final now = DateTime.now();

    return Material(
      color: const Color(0xFF18191F),
      elevation: 12,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
        ),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.speed, size: 17, color: Color(0xFFFB7299)),
                const SizedBox(width: 6),
                const Text(
                  '性能与网络诊断',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
                const Spacer(),
                TextButton(
                  onPressed: onCopy,
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                  child: Text(copied ? '已复制' : '复制日志'),
                ),
                TextButton(
                  onPressed: diag.resetStats,
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                  child: const Text('清空'),
                ),
                TextButton(
                  onPressed: onDisableHud,
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                  child: const Text(
                    '关闭浮窗',
                    style: TextStyle(color: Colors.white60),
                  ),
                ),
                IconButton(
                  key: const Key('perf_close_panel'),
                  onPressed: onClosePanel,
                  icon: const Icon(Icons.close, size: 18, color: Colors.white60),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
            const SizedBox(height: 6),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.05),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Wrap(
                spacing: 14,
                runSpacing: 6,
                children: [
                  _metric('FPS', diag.fps.toStringAsFixed(0)),
                  _metric('Build', '${diag.lastBuildMs.toStringAsFixed(1)}ms'),
                  _metric(
                    'Raster',
                    '${diag.lastRasterMs.toStringAsFixed(1)}ms',
                  ),
                  _metric('5s峰值', '${diag.peakFrameMs.toStringAsFixed(1)}ms'),
                  _metric('卡顿帧', '${diag.jankCount}'),
                  _metric(
                    '图片缓存命中',
                    '${diag.imageHitRate.toStringAsFixed(0)}%',
                  ),
                ],
              ),
            ),
            if (inFlight.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                '正在请求中 (${inFlight.length})',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF38BDF8),
                ),
              ),
              const SizedBox(height: 4),
              for (final req in inFlight)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          req.path.isEmpty ? '(unknown)' : req.path,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: Colors.white70,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '${(now.difference(req.startedAt).inMilliseconds / 1000.0).toStringAsFixed(1)}s...',
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF38BDF8),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
            const SizedBox(height: 10),
            Text(
              '最近接口耗时 (${requests.length})',
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: Colors.white70,
              ),
            ),
            const SizedBox(height: 4),
            Flexible(
              child: requests.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.all(14),
                      child: Center(
                        child: Text(
                          '暂无请求记录',
                          style: TextStyle(color: Colors.white38, fontSize: 12),
                        ),
                      ),
                    )
                  : ListView.separated(
                      shrinkWrap: true,
                      itemCount: requests.length,
                      separatorBuilder: (_, _) =>
                          const Divider(height: 1, color: Colors.white10),
                      itemBuilder: (context, index) {
                        final r = requests[index];
                        final color = !r.ok
                            ? Colors.redAccent
                            : (r.durationMs >= 1000
                                  ? Colors.redAccent
                                  : (r.durationMs >= 500
                                        ? Colors.amberAccent
                                        : const Color(0xFF4ADE80)));
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      r.path,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: Colors.white70,
                                      ),
                                    ),
                                  ),
                                  if (r.retries > 0)
                                    Padding(
                                      padding: const EdgeInsets.only(right: 6),
                                      child: Text(
                                        '重试x${r.retries}',
                                        style: const TextStyle(
                                          fontSize: 10.5,
                                          color: Colors.amberAccent,
                                        ),
                                      ),
                                    ),
                                  Text(
                                    r.ok
                                        ? '${r.durationMs}ms'
                                        : '失败 ${r.durationMs}ms',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: color,
                                    ),
                                  ),
                                ],
                              ),
                              if (!r.ok &&
                                  r.errorSummary != null &&
                                  r.errorSummary!.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(top: 2),
                                  child: Text(
                                    r.errorSummary!,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      color: Colors.redAccent.withValues(
                                        alpha: 0.85,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _metric(String label, String value) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '$label ',
          style: const TextStyle(fontSize: 11.5, color: Colors.white54),
        ),
        Text(
          value,
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: Colors.white,
          ),
        ),
      ],
    );
  }
}
