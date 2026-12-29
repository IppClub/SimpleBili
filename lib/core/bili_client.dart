import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:encrypt/encrypt.dart' show RSAKeyParser;
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pointycastle/export.dart';
import 'http_adapter_config.dart';
import 'models.dart';
import 'perf_diagnostics.dart';
import 'secure_storage.dart';
import 'wbi_sign.dart';

final biliClientProvider = Provider<BiliClient>((ref) {
  return BiliClient();
});

enum CookieCheckResult { valid, invalid, networkError }

class BiliClient {
  static const String _cookieStorageKey = 'bili_cookie';
  static const String _refreshTokenStorageKey = 'bili_refresh_token';

  /// B 站 Web 端 Cookie 刷新官方 RSA-OAEP 公钥
  static const String _correspondPublicKeyPem = '''
-----BEGIN PUBLIC KEY-----
MIGfMA0GCSqGSIb3DQEBAQUAA4GNADCBiQKBgQDLgd2OAkcGVtoE3ThUREbio0Eg
Uc/prcajMKXvkCKFCWhJYJcLkcM2DKKcSeFpD/j6Boy538YXnR6VhcuUJOhH2x71
nzPjfdTcqMz7djHum0qPZA0AyCBDABUqCrfNgCiJ00Ra7GmRj+YCK1NJEuewlb40
JNrRuoEUXpabUzGB8QIDAQAB
-----END PUBLIC KEY-----''';

  final SecureStorage _storage;
  late final Dio _dio;
  String _cookie = '';
  String? _refreshToken;
  bool _isInitialized = false;
  Future<void>? _initFuture;
  bool _isRefreshing = false;

  CurrentUser? _currentUser;
  String? wbiImgKey;
  String? wbiSubKey;
  String? _wbiKeysDate;

  BiliClient({SecureStorage? storage}) : _storage = storage ?? SecureStorage() {
    _dio = Dio(
      BaseOptions(
        baseUrl: 'https://api.bilibili.com',
        connectTimeout: const Duration(seconds: 10),
        receiveTimeout: const Duration(seconds: 15),
        headers: {
          'User-Agent':
              'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/123.0.0.0 Safari/537.36',
          'Referer': 'https://www.bilibili.com',
          'Origin': 'https://www.bilibili.com',
        },
      ),
    );
    configureBiliDioAdapter(_dio);

    _dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          if (options.extra['_perf_id'] == null) {
            options.extra['_perf_id'] = PerfDiagnostics.instance.startRequest(
              options.path,
            );
          }
          if (!_isInitialized) {
            await init();
          }
          if (_cookie.isNotEmpty) {
            options.headers['Cookie'] = _cookie;
          }
          return handler.next(options);
        },
        onResponse: (response, handler) async {
          final setCookies = response.headers['set-cookie'];
          if (setCookies != null && setCookies.isNotEmpty) {
            await mergeSetCookies(setCookies);
          }

          // 登录态过期 (-101) 自动刷新重试一次
          if (response.data is Map &&
              response.data['code'] == -101 &&
              !_isRefreshing &&
              _refreshToken != null &&
              response.requestOptions.extra['_retried_auth'] != true) {
            _isRefreshing = true;
            try {
              final refreshed = await _tryRefreshCookie();
              if (refreshed) {
                final opts = response.requestOptions;
                opts.headers['Cookie'] = _cookie;
                opts.extra['_retried_auth'] = true;
                final retryResponse = await _dio.fetch(opts);
                _isRefreshing = false;
                return handler.next(retryResponse);
              }
            } catch (e) {
              debugPrint('[BiliClient] Auto refresh retry error: $e');
            } finally {
              _isRefreshing = false;
            }
          }

          PerfDiagnostics.instance.finishRequest(
            response.requestOptions.extra['_perf_id'] as int?,
            path: response.requestOptions.path,
            statusCode: response.statusCode,
            ok: true,
            retries: (response.requestOptions.extra['_net_retry'] as int?) ?? 0,
          );
          return handler.next(response);
        },
        onError: (error, handler) async {
          final opts = error.requestOptions;
          final retryCount = (opts.extra['_net_retry'] as int?) ?? 0;
          final isIdempotentGet = opts.method.toUpperCase() == 'GET';
          final isTransient =
              error.error is HandshakeException ||
              error.error is SocketException ||
              error.type == DioExceptionType.connectionError ||
              error.type == DioExceptionType.connectionTimeout;

          if (isIdempotentGet && isTransient && retryCount < 2) {
            opts.extra['_net_retry'] = retryCount + 1;
            await Future<void>.delayed(
              Duration(milliseconds: 250 * (retryCount + 1)),
            );
            try {
              final retryRes = await _dio.fetch(opts);
              return handler.resolve(retryRes);
            } catch (_) {}
          }
          PerfDiagnostics.instance.finishRequest(
            opts.extra['_perf_id'] as int?,
            path: opts.path,
            statusCode: error.response?.statusCode,
            ok: false,
            retries: retryCount,
            errorSummary: error.message ?? error.error?.toString(),
          );
          return handler.next(error);
        },
      ),
    );
  }

  Dio get dio => _dio;
  String get cookie => _cookie;
  String? get refreshToken => _refreshToken;
  CurrentUser? get currentUser => _currentUser;

  /// 并发安全的初始化
  Future<void> init() {
    if (_isInitialized) return Future.value();
    return _initFuture ??= _doInit();
  }

  Future<void> _doInit() async {
    try {
      final results = await Future.wait([
        _storage.read(_cookieStorageKey),
        _storage.read(_refreshTokenStorageKey),
      ]);
      _cookie = results[0] ?? '';
      _refreshToken = results[1];
      _isInitialized = true;

      if (_cookie.isNotEmpty && !_cookie.contains('buvid3')) {
        await _ensureBuvidCookies();
      }
    } finally {
      _initFuture = null;
    }
  }

  Future<void> saveCookie(String cookie) async {
    _cookie = cookie;
    _isInitialized = true;
    await _storage.write(_cookieStorageKey, cookie);
    if (_cookie.isNotEmpty && !_cookie.contains('buvid3')) {
      await _ensureBuvidCookies();
    }
  }

  Future<void> saveRefreshToken(String token) async {
    _refreshToken = token;
    await _storage.write(_refreshTokenStorageKey, token);
  }

  Future<void> clearCookie() async {
    _cookie = '';
    _refreshToken = null;
    _currentUser = null;
    wbiImgKey = null;
    wbiSubKey = null;
    _wbiKeysDate = null;
    await _storage.delete(_cookieStorageKey);
    await _storage.delete(_refreshTokenStorageKey);
  }

  static Map<String, String> parseCookieMap(String rawCookie) {
    final cookieMap = <String, String>{};
    for (final part in rawCookie.split(';')) {
      final trimmed = part.trim();
      if (trimmed.isEmpty) continue;
      final idx = trimmed.indexOf('=');
      if (idx > 0) {
        cookieMap[trimmed.substring(0, idx).trim()] = trimmed
            .substring(idx + 1)
            .trim();
      }
    }
    return cookieMap;
  }

  static String serializeCookieMap(Map<String, String> cookieMap) {
    return cookieMap.entries.map((e) => '${e.key}=${e.value}').join('; ');
  }

  String? getCookieValue(String key) {
    if (_cookie.isEmpty) return null;
    return parseCookieMap(_cookie)[key];
  }

  /// 生成符合 B 站格式的设备指纹 buvid
  static String _generateBuvid() {
    final mac = <String>[];
    final random = Random();
    for (var i = 0; i < 6; i++) {
      final num = random.nextInt(256).toRadixString(16).padLeft(2, '0');
      mac.add(num);
    }
    final md5Str = md5Hash(mac.join(':'));
    final arr = md5Str.split('');
    return 'XY${arr[2]}${arr[12]}${arr[22]}$md5Str';
  }

  static String md5Hash(String input) {
    return md5.convert(utf8.encode(input)).toString();
  }

  Future<void> _ensureBuvidCookies() async {
    final cookieMap = parseCookieMap(_cookie);
    bool changed = false;

    if (!cookieMap.containsKey('buvid3')) {
      cookieMap['buvid3'] = '${_generateBuvid()}infoc';
      changed = true;
    }
    if (!cookieMap.containsKey('buvid4')) {
      final uuid = _generateBuvid();
      final now = DateTime.now();
      final formatted =
          '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}'
          '${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}${now.second.toString().padLeft(2, '0')}';
      cookieMap['buvid4'] = '$uuid$formatted';
      changed = true;
    }
    if (!cookieMap.containsKey('b_nut')) {
      cookieMap['b_nut'] = (DateTime.now().millisecondsSinceEpoch ~/ 1000)
          .toString();
      changed = true;
    }

    if (changed) {
      _cookie = serializeCookieMap(cookieMap);
      await _storage.write(_cookieStorageKey, _cookie);
    }
  }

  Future<void> mergeSetCookies(List<String> setCookies) async {
    final cookieMap = parseCookieMap(_cookie);
    bool changed = false;
    for (final raw in setCookies) {
      final pair = raw.split(';').first.trim();
      final idx = pair.indexOf('=');
      if (idx > 0) {
        final key = pair.substring(0, idx).trim();
        final value = pair.substring(idx + 1).trim();
        if (key.isNotEmpty && cookieMap[key] != value) {
          cookieMap[key] = value;
          changed = true;
        }
      }
    }
    if (changed) {
      _cookie = serializeCookieMap(cookieMap);
      await _storage.write(_cookieStorageKey, _cookie);
    }
  }

  /// 生成 B 站 Cookie 刷新所需的 correspondPath（RSA-OAEP SHA-256）
  static String generateCorrespondPath(int timestampMs) {
    final parser = RSAKeyParser();
    final publicKey = parser.parse(_correspondPublicKeyPem) as RSAPublicKey;
    final encryptor = OAEPEncoding.withSHA256(RSAEngine())
      ..init(true, PublicKeyParameter<RSAPublicKey>(publicKey));
    final input = Uint8List.fromList(utf8.encode('refresh_$timestampMs'));
    final cipher = encryptor.process(input);
    final sb = StringBuffer();
    for (final b in cipher) {
      sb.write(b.toRadixString(16).padLeft(2, '0'));
    }
    return sb.toString();
  }

  Future<String?> _fetchRefreshCsrf() async {
    final ts = DateTime.now().millisecondsSinceEpoch;
    final correspondPath = generateCorrespondPath(ts);
    final res = await _dio.get<String>(
      'https://www.bilibili.com/correspond/1/$correspondPath',
      options: Options(responseType: ResponseType.plain),
    );
    final html = res.data ?? '';
    final match = RegExp(r'<div id="1-name">([^<]+)</div>').firstMatch(html);
    return match?.group(1)?.trim();
  }

  /// 完整的 B 站 Web Cookie 自动刷新流程（获取 refresh_csrf -> 刷新 -> 确认注销旧 token）
  Future<bool> _tryRefreshCookie() async {
    final oldRefreshToken = _refreshToken;
    if (oldRefreshToken == null || oldRefreshToken.isEmpty) return false;
    final csrf = getCookieValue('bili_jct') ?? '';
    if (csrf.isEmpty) return false;

    try {
      final refreshCsrf = await _fetchRefreshCsrf();
      if (refreshCsrf == null || refreshCsrf.isEmpty) {
        debugPrint('[BiliClient] Failed to parse refresh_csrf');
        return false;
      }

      final res = await _dio.post(
        'https://passport.bilibili.com/x/passport-login/web/cookie/refresh',
        data: {
          'csrf': csrf,
          'refresh_csrf': refreshCsrf,
          'refresh_token': oldRefreshToken,
          'source': 'main_web',
        },
        options: Options(
          contentType: Headers.formUrlEncodedContentType,
          headers: {'Cookie': _cookie},
        ),
      );

      if (res.data is Map && res.data['code'] == 0) {
        final setCookies = res.headers['set-cookie'];
        if (setCookies != null && setCookies.isNotEmpty) {
          await mergeSetCookies(setCookies);
        }
        final newRefreshToken = res.data['data']?['refresh_token'];
        if (newRefreshToken is String && newRefreshToken.isNotEmpty) {
          await saveRefreshToken(newRefreshToken);
        }

        // 确认刷新以注销旧 refresh_token
        final newCsrf = getCookieValue('bili_jct') ?? csrf;
        try {
          await _dio.post(
            'https://passport.bilibili.com/x/passport-login/web/confirm/refresh',
            data: {'csrf': newCsrf, 'refresh_token': oldRefreshToken},
            options: Options(
              contentType: Headers.formUrlEncodedContentType,
              headers: {'Cookie': _cookie},
            ),
          );
        } catch (e) {
          debugPrint('[BiliClient] confirm/refresh warning: $e');
        }
        return true;
      }
    } catch (e) {
      debugPrint('[BiliClient] Cookie refresh failed: $e');
    }
    return false;
  }

  void _updateFromNavData(Map<String, dynamic> data) {
    if (data['isLogin'] == true) {
      _currentUser = CurrentUser.fromNavData(data);
    }
    final wbiImg = data['wbi_img'];
    if (wbiImg is Map) {
      final imgUrl = wbiImg['img_url']?.toString() ?? '';
      final subUrl = wbiImg['sub_url']?.toString() ?? '';
      if (imgUrl.isNotEmpty && subUrl.isNotEmpty) {
        wbiImgKey = imgUrl.split('/').last.split('.').first;
        wbiSubKey = subUrl.split('/').last.split('.').first;
        _wbiKeysDate = _todayKey();
      }
    }
  }

  static String _todayKey() {
    final now = DateTime.now();
    return '${now.year}-${now.month}-${now.day}';
  }

  /// 校验当前 Cookie 是否有效；严格区分网络异常与登录失效
  Future<CookieCheckResult> checkCookieStatus() async {
    if (_cookie.isEmpty) return CookieCheckResult.invalid;
    try {
      final res = await _dio.get('/x/web-interface/nav');
      final body = res.data;
      if (body is Map<String, dynamic>) {
        final data = body['data'];
        if (body['code'] == 0 &&
            data is Map<String, dynamic> &&
            data['isLogin'] == true) {
          _updateFromNavData(data);
          return CookieCheckResult.valid;
        }
        // 明确未登录：尝试使用 refresh_token 自动续期
        if (_refreshToken != null && _refreshToken!.isNotEmpty) {
          final refreshed = await _tryRefreshCookie();
          if (refreshed) {
            final retryRes = await _dio.get('/x/web-interface/nav');
            final retryBody = retryRes.data;
            if (retryBody is Map<String, dynamic> &&
                retryBody['code'] == 0 &&
                retryBody['data'] is Map<String, dynamic> &&
                retryBody['data']['isLogin'] == true) {
              _updateFromNavData(retryBody['data'] as Map<String, dynamic>);
              return CookieCheckResult.valid;
            }
          }
        }
        return CookieCheckResult.invalid;
      }
      return CookieCheckResult.networkError;
    } on DioException catch (e) {
      debugPrint('[BiliClient] checkCookieStatus network error: ${e.message}');
      return CookieCheckResult.networkError;
    } catch (e) {
      debugPrint('[BiliClient] checkCookieStatus error: $e');
      return CookieCheckResult.networkError;
    }
  }

  Future<bool> checkCookieValid() async {
    return await checkCookieStatus() == CookieCheckResult.valid;
  }

  /// 获取当前登录用户（优先读取内存缓存，避免重复请求 /nav）
  Future<CurrentUser?> getCurrentUser({bool forceRefresh = false}) async {
    if (!forceRefresh && _currentUser != null && _currentUser!.mid > 0) {
      return _currentUser;
    }
    try {
      final res = await _dio.get('/x/web-interface/nav');
      if (res.data is Map &&
          res.data['code'] == 0 &&
          res.data['data'] is Map<String, dynamic>) {
        _updateFromNavData(res.data['data'] as Map<String, dynamic>);
        return _currentUser;
      }
    } catch (e) {
      debugPrint('[BiliClient] getCurrentUser failed: $e');
    }
    return _currentUser;
  }

  /// 获取 WBI 密钥（按自然日自动过期，支持强制刷新）
  Future<void> fetchWbiKeys({bool forceRefresh = false}) async {
    final today = _todayKey();
    if (!forceRefresh &&
        wbiImgKey != null &&
        wbiSubKey != null &&
        _wbiKeysDate == today) {
      return;
    }

    try {
      final res = await _dio.get('/x/web-interface/nav');
      if (res.data is Map && res.data['data'] is Map<String, dynamic>) {
        _updateFromNavData(res.data['data'] as Map<String, dynamic>);
      }
    } catch (e) {
      debugPrint('[BiliClient] Fetch WBI keys failed: $e');
    }
  }

  /// 统一发起 WBI 签名 GET 请求；若遇 -403 签名失效则自动刷新密钥重试一次
  Future<Response<dynamic>> getWithWbi(
    String path, {
    required Map<String, dynamic> params,
  }) async {
    await fetchWbiKeys();
    if (wbiImgKey == null || wbiSubKey == null) {
      throw Exception('无法获取 WBI 签名密钥，请检查网络连接');
    }

    final signed = WbiSign.sign(params, wbiImgKey!, wbiSubKey!);
    final res = await _dio.get(path, queryParameters: signed);

    if (res.data is Map && res.data['code'] == -403) {
      await fetchWbiKeys(forceRefresh: true);
      if (wbiImgKey != null && wbiSubKey != null) {
        final retrySigned = WbiSign.sign(params, wbiImgKey!, wbiSubKey!);
        return _dio.get(path, queryParameters: retrySigned);
      }
    }
    return res;
  }
}
