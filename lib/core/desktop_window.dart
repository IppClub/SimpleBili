import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Windows 原生桌面窗口与 DPAPI 通道封装
class DesktopWindow {
  static const MethodChannel _channel = MethodChannel('simple_bili/desktop');
  static const String _boundsPrefKey = 'desktop_window_bounds';

  static bool get isWindows =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

  static Future<String?> protectString(String plain) async {
    if (!isWindows) return null;
    try {
      return await _channel.invokeMethod<String>('protectString', plain);
    } catch (_) {
      return null;
    }
  }

  static Future<String?> unprotectString(String cipher) async {
    if (!isWindows) return null;
    try {
      return await _channel.invokeMethod<String>('unprotectString', cipher);
    } catch (_) {
      return null;
    }
  }

  static Future<void> setFullscreen(bool fullscreen) async {
    if (!isWindows) return;
    try {
      await _channel.invokeMethod<bool>('setFullscreen', fullscreen);
    } catch (e) {
      debugPrint('[DesktopWindow] setFullscreen failed: $e');
    }
  }

  static Future<void> setAlwaysOnTop(bool alwaysOnTop) async {
    if (!isWindows) return;
    try {
      await _channel.invokeMethod<bool>('setAlwaysOnTop', alwaysOnTop);
    } catch (e) {
      debugPrint('[DesktopWindow] setAlwaysOnTop failed: $e');
    }
  }

  static Future<void> restoreSavedBounds() async {
    if (!isWindows) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_boundsPrefKey);
      if (raw == null || raw.isEmpty) return;
      final parts = raw.split(',');
      if (parts.length != 4) return;
      final x = int.tryParse(parts[0]);
      final y = int.tryParse(parts[1]);
      final w = int.tryParse(parts[2]);
      final h = int.tryParse(parts[3]);
      if (x == null || y == null || w == null || h == null) return;
      await _channel.invokeMethod<void>('setWindowBounds', {
        'x': x,
        'y': y,
        'width': w,
        'height': h,
      });
    } catch (e) {
      debugPrint('[DesktopWindow] restoreSavedBounds failed: $e');
    }
  }

  static Future<void> saveCurrentBounds() async {
    if (!isWindows) return;
    try {
      final res = await _channel.invokeMapMethod<String, dynamic>(
        'getWindowBounds',
      );
      if (res == null || res.isEmpty) return;
      final x = res['x'];
      final y = res['y'];
      final w = res['width'];
      final h = res['height'];
      if (x is int && y is int && w is int && h is int && w >= 480 && h >= 360) {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_boundsPrefKey, '$x,$y,$w,$h');
      }
    } catch (e) {
      debugPrint('[DesktopWindow] saveCurrentBounds failed: $e');
    }
  }
}
