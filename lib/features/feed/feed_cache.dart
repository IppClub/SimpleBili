import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/models.dart';

class FeedCacheData {
  final List<DynamicVideoItem> items;
  final List<FollowGroup> groups;

  const FeedCacheData({required this.items, required this.groups});
}

/// 首页动态与关注分组轻量本地缓存（实现冷启动秒开首屏，随后后台静默刷新）
class FeedCache {
  static const String _itemsKey = 'simple_bili_feed_cache_items_v1';
  static const String _groupsKey = 'simple_bili_feed_cache_groups_v1';
  static const int _maxCachedItems = 20;

  static Future<FeedCacheData> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final itemsRaw = prefs.getString(_itemsKey);
      final groupsRaw = prefs.getString(_groupsKey);

      final items = <DynamicVideoItem>[];
      if (itemsRaw != null && itemsRaw.isNotEmpty) {
        final decoded = jsonDecode(itemsRaw);
        if (decoded is List) {
          for (final e in decoded) {
            if (e is Map<String, dynamic>) {
              items.add(DynamicVideoItem.fromCacheJson(e));
            }
          }
        }
      }

      final groups = <FollowGroup>[];
      if (groupsRaw != null && groupsRaw.isNotEmpty) {
        final decoded = jsonDecode(groupsRaw);
        if (decoded is List) {
          for (final e in decoded) {
            if (e is Map<String, dynamic>) {
              groups.add(FollowGroup.fromJson(e));
            }
          }
        }
      }

      return FeedCacheData(items: items, groups: groups);
    } catch (_) {
      return const FeedCacheData(items: [], groups: []);
    }
  }

  static Future<void> saveItems(List<DynamicVideoItem> items) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final capped = items.take(_maxCachedItems).map((e) => e.toCacheJson()).toList();
      await prefs.setString(_itemsKey, jsonEncode(capped));
    } catch (_) {}
  }

  static Future<void> saveGroups(List<FollowGroup> groups) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final encoded = groups.map((e) => e.toCacheJson()).toList();
      await prefs.setString(_groupsKey, jsonEncode(encoded));
    } catch (_) {}
  }

  static Future<void> clear() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_itemsKey);
      await prefs.remove(_groupsKey);
    } catch (_) {}
  }
}
