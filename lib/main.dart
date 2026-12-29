import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'core/desktop_window.dart';
import 'core/perf_diagnostics.dart';
import 'core/router.dart';
import 'shared/app_theme.dart';
import 'shared/perf_overlay.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  // 非阻塞恢复上次 Windows 窗口位置与大小及诊断开关，MediaKit 延迟至进入播放页按需加载
  unawaited(DesktopWindow.restoreSavedBounds());
  unawaited(PerfDiagnostics.instance.init());

  runApp(const ProviderScope(child: SimpleBiApp()));
}

class SimpleBiApp extends ConsumerStatefulWidget {
  const SimpleBiApp({super.key});

  @override
  ConsumerState<SimpleBiApp> createState() => _SimpleBiAppState();
}

class _SimpleBiAppState extends ConsumerState<SimpleBiApp>
    with WidgetsBindingObserver {
  Timer? _boundsSaveTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    _boundsSaveTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeMetrics() {
    if (!DesktopWindow.isWindows) return;
    _boundsSaveTimer?.cancel();
    _boundsSaveTimer = Timer(const Duration(milliseconds: 800), () {
      DesktopWindow.saveCurrentBounds();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (DesktopWindow.isWindows &&
        (state == AppLifecycleState.inactive ||
            state == AppLifecycleState.paused ||
            state == AppLifecycleState.detached)) {
      DesktopWindow.saveCurrentBounds();
    }
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(routerProvider);

    return MaterialApp.router(
      title: 'SimpleBili',
      theme: AppTheme.darkTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: ThemeMode.dark,
      routerConfig: router,
      builder: (context, child) =>
          PerfOverlayHost(child: child ?? const SizedBox.shrink()),
      debugShowCheckedModeBanner: false,
    );
  }
}
