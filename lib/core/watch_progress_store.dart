import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

/// 本地视频播放进度持久化（LRU 上限 300 条，支持断点续播）
class WatchProgressStore {
  static const String _prefKey = 'simple_bili_watch_progress_v1';
  static const int _maxEntries = 300;

  static String _entryKey(String bvid, int cid) => '${bvid}_$cid';

  static Future<Map<String, int>> _loadAll() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefKey);
    if (raw == null || raw.isEmpty) return <String, int>{};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return decoded.map(
          (key, value) => MapEntry(key, (value as num?)?.toInt() ?? 0),
        );
      }
    } catch (_) {}
    return <String, int>{};
  }

  static Future<int?> getProgressSeconds(String bvid, int cid) async {
    final map = await _loadAll();
    final sec = map[_entryKey(bvid, cid)];
    if (sec == null || sec <= 3) return null;
    return sec;
  }

  static Future<void> saveProgressSeconds({
    required String bvid,
    required int cid,
    required int positionSeconds,
    required int durationSeconds,
  }) async {
    if (bvid.isEmpty || cid <= 0 || durationSeconds <= 15) return;
    final map = await _loadAll();
    final key = _entryKey(bvid, cid);

    // 接近播完（剩余不足 5 秒）或刚开始（小于 3 秒）时清除断点
    if (positionSeconds < 3 || positionSeconds >= durationSeconds - 5) {
      if (map.remove(key) != null) {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_prefKey, jsonEncode(map));
      }
      return;
    }

    map.remove(key);
    map[key] = positionSeconds;
    while (map.length > _maxEntries) {
      map.remove(map.keys.first);
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefKey, jsonEncode(map));
  }

  static Future<void> clearAll() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_prefKey);
  }
}
