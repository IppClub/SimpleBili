import 'package:shared_preferences/shared_preferences.dart';
import 'desktop_window.dart';

/// 敏感凭证存储：Windows 下通过系统 DPAPI 加密落盘，自动兼容并平滑迁移旧明文数据
class SecureStorage {
  static const String _dpapiPrefix = 'dpapi:';

  Future<String?> read(String key) async {
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getString(key);
    if (stored == null || stored.isEmpty) return null;

    if (stored.startsWith(_dpapiPrefix)) {
      final cipher = stored.substring(_dpapiPrefix.length);
      return DesktopWindow.unprotectString(cipher);
    }

    // 旧明文数据：若在 Windows 平台，顺手迁移加密存储
    if (DesktopWindow.isWindows) {
      final protected = await DesktopWindow.protectString(stored);
      if (protected != null) {
        await prefs.setString(key, '$_dpapiPrefix$protected');
      }
    }
    return stored;
  }

  Future<void> write(String key, String value) async {
    final prefs = await SharedPreferences.getInstance();
    if (value.isEmpty) {
      await prefs.remove(key);
      return;
    }

    if (DesktopWindow.isWindows) {
      final protected = await DesktopWindow.protectString(value);
      if (protected != null) {
        await prefs.setString(key, '$_dpapiPrefix$protected');
        return;
      }
    }
    await prefs.setString(key, value);
  }

  Future<void> delete(String key) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(key);
  }
}
