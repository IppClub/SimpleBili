import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../core/formatters.dart';
import '../core/http_adapter_config.dart';
import '../core/perf_diagnostics.dart';

/// 二级（内存 LRU + 磁盘持久化）网络图片缓存管理器
class ImageCacheManager {
  static final ImageCacheManager _instance = ImageCacheManager._();
  static ImageCacheManager get instance => _instance;

  ImageCacheManager._();

  /// 内存缓存上限（默认 25MB，配合 Flutter 自身解码缓存避免双份暴涨）
  int maxMemoryBytes = 25 * 1024 * 1024;

  /// 磁盘缓存上限（默认 150MB）
  int maxDiskBytes = 150 * 1024 * 1024;

  int _currentBytes = 0;
  int get currentBytes => _currentBytes;

  final LinkedHashMap<String, Uint8List> _cache = LinkedHashMap();
  final Map<String, Future<Uint8List?>> _pending = {};
  Directory? _diskDir;
  bool _diskCleanupScheduled = false;

  static final Dio _dio = _createImageDio();

  static Dio _createImageDio() {
    final dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 10),
        receiveTimeout: const Duration(seconds: 15),
        headers: {
          'Referer': 'https://www.bilibili.com',
          'User-Agent':
              'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/123.0.0.0 Safari/537.36',
        },
        responseType: ResponseType.bytes,
      ),
    );
    configureBiliDioAdapter(dio);
    return dio;
  }

  Future<Directory?> _getDiskDir() async {
    if (kIsWeb) return null;
    if (_diskDir != null) return _diskDir;
    try {
      String basePath;
      if (Platform.isWindows) {
        final localAppData = Platform.environment['LOCALAPPDATA'];
        basePath = (localAppData != null && localAppData.isNotEmpty)
            ? '$localAppData\\SimpleBili\\image_cache'
            : '${Directory.systemTemp.path}\\SimpleBili\\image_cache';
      } else {
        basePath = '${Directory.systemTemp.path}/simple_bili_image_cache';
      }
      final dir = Directory(basePath);
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      _diskDir = dir;
      if (!_diskCleanupScheduled) {
        _diskCleanupScheduled = true;
        Future<void>.delayed(const Duration(seconds: 15), _trimDiskCache);
      }
      return _diskDir;
    } catch (_) {
      return null;
    }
  }

  static String _cacheFileName(String url) {
    return md5.convert(utf8.encode(url)).toString();
  }

  Uint8List? get(String url) {
    final data = _cache.remove(url);
    if (data != null) {
      _cache[url] = data;
    }
    return data;
  }

  void put(String url, Uint8List data) {
    final old = _cache.remove(url);
    if (old != null) {
      _currentBytes -= old.length;
    }

    if (data.length > maxMemoryBytes) return;

    _cache[url] = data;
    _currentBytes += data.length;

    while (_currentBytes > maxMemoryBytes && _cache.isNotEmpty) {
      final firstKey = _cache.keys.first;
      final removed = _cache.remove(firstKey);
      if (removed != null) {
        _currentBytes -= removed.length;
      }
    }
  }

  void remove(String url) {
    final data = _cache.remove(url);
    if (data != null) {
      _currentBytes -= data.length;
    }
  }

  void clearMemory() {
    _cache.clear();
    _currentBytes = 0;
    _pending.clear();
  }

  void clear() => clearMemory();

  Future<int> getDiskCacheBytes() async {
    final dir = await _getDiskDir();
    if (dir == null) return 0;
    int total = 0;
    try {
      await for (final entity in dir.list()) {
        if (entity is File) {
          total += (await entity.stat()).size;
        }
      }
    } catch (_) {}
    return total;
  }

  Future<void> clearAllCache() async {
    clearMemory();
    final dir = await _getDiskDir();
    if (dir == null) return;
    try {
      await for (final entity in dir.list()) {
        if (entity is File) {
          await entity.delete().catchError((_) => entity);
        }
      }
    } catch (_) {}
  }

  int get length => _cache.length;

  Future<Uint8List?> fetch(String url) async {
    final cached = get(url);
    if (cached != null) {
      PerfDiagnostics.instance.recordImageHit();
      return cached;
    }

    if (_pending.containsKey(url)) {
      return _pending[url];
    }

    final future = _fetchFromDiskOrNetwork(url);
    _pending[url] = future;
    try {
      return await future;
    } finally {
      _pending.remove(url);
    }
  }

  Future<Uint8List?> _fetchFromDiskOrNetwork(String url) async {
    // 1. 尝试磁盘缓存
    final dir = await _getDiskDir();
    File? diskFile;
    if (dir != null) {
      diskFile = File('${dir.path}${Platform.pathSeparator}${_cacheFileName(url)}');
      try {
        if (await diskFile.exists()) {
          final bytes = await diskFile.readAsBytes();
          if (bytes.isNotEmpty) {
            PerfDiagnostics.instance.recordImageHit();
            put(url, bytes);
            return bytes;
          }
        }
      } catch (_) {}
    }

    // 2. 发起网络下载
    PerfDiagnostics.instance.recordImageMiss();
    try {
      final response = await _dio.get<List<int>>(url);
      if (response.data != null && response.data!.isNotEmpty) {
        final bytes = Uint8List.fromList(response.data!);
        put(url, bytes);
        if (diskFile != null) {
          diskFile.writeAsBytes(bytes, flush: false).catchError((_) => diskFile!);
        }
        return bytes;
      }
    } catch (_) {}
    return null;
  }

  Future<void> _trimDiskCache() async {
    final dir = _diskDir;
    if (dir == null) return;
    try {
      final entries = <MapEntry<File, FileStat>>[];
      int totalBytes = 0;
      await for (final entity in dir.list()) {
        if (entity is File) {
          final stat = await entity.stat();
          totalBytes += stat.size;
          entries.add(MapEntry(entity, stat));
        }
      }
      if (totalBytes <= maxDiskBytes) return;
      entries.sort((a, b) => a.value.modified.compareTo(b.value.modified));
      for (final entry in entries) {
        if (totalBytes <= (maxDiskBytes * 0.8).toInt()) break;
        try {
          await entry.key.delete();
          totalBytes -= entry.value.size;
        } catch (_) {}
      }
    } catch (_) {}
  }
}

/// 带二级缓存、B 站 CDN 自动缩略图与滚动防错位的网络图片组件
class CachedImage extends StatefulWidget {
  final String url;
  final double? width;
  final double? height;
  final int? thumbWidth;
  final int? thumbHeight;
  final BoxFit fit;
  final Widget Function(BuildContext context)? errorBuilder;

  const CachedImage({
    super.key,
    required this.url,
    this.width,
    this.height,
    this.thumbWidth,
    this.thumbHeight,
    this.fit = BoxFit.cover,
    this.errorBuilder,
  });

  @override
  State<CachedImage> createState() => _CachedImageState();
}

class _CachedImageState extends State<CachedImage> {
  Uint8List? _data;
  bool _hasError = false;
  bool _loading = true;
  late String _resolvedUrl;

  @override
  void initState() {
    super.initState();
    _resolvedUrl = _computeUrl();
    _load();
  }

  @override
  void didUpdateWidget(CachedImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextUrl = _computeUrl();
    if (nextUrl != _resolvedUrl) {
      _resolvedUrl = nextUrl;
      _load();
    }
  }

  String _computeUrl() {
    return Formatters.normalizeBiliImageUrl(
      widget.url,
      width: widget.thumbWidth,
      height: widget.thumbHeight,
    );
  }

  void _load() {
    final targetUrl = _resolvedUrl;
    if (targetUrl.isEmpty) {
      _data = null;
      _hasError = true;
      _loading = false;
      return;
    }

    final cached = ImageCacheManager.instance.get(targetUrl);
    if (cached != null) {
      _data = cached;
      _hasError = false;
      _loading = false;
      return;
    }

    _data = null;
    _loading = true;
    _hasError = false;

    ImageCacheManager.instance.fetch(targetUrl).then((bytes) {
      // 防止列表快速滚动复用 State 时旧请求覆盖新图
      if (!mounted || targetUrl != _resolvedUrl) return;
      setState(() {
        _data = bytes;
        _hasError = bytes == null;
        _loading = false;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return SizedBox(
        width: widget.width,
        height: widget.height,
        child: Container(color: Colors.grey[900]),
      );
    }

    if (_hasError || _data == null) {
      return widget.errorBuilder?.call(context) ??
          Container(
            width: widget.width,
            height: widget.height,
            color: Colors.grey[900],
            child: const Icon(Icons.broken_image, color: Colors.white24),
          );
    }

    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1.0;
    final int? decodeWidth = widget.width != null
        ? (widget.width! * dpr).round()
        : widget.thumbWidth;

    return Image.memory(
      _data!,
      width: widget.width,
      height: widget.height,
      cacheWidth: decodeWidth,
      fit: widget.fit,
      gaplessPlayback: true,
    );
  }
}
