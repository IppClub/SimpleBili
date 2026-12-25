import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/bili_client.dart';

final authServiceProvider = Provider<AuthService>((ref) {
  return AuthService(ref.read(biliClientProvider));
});

class AuthService {
  final BiliClient _client;

  AuthService(this._client);

  Future<void> _mergeAndSaveLoginCookies({
    required Map<String, dynamic> loginData,
    List<String>? setCookies,
  }) async {
    final cookieMap = BiliClient.parseCookieMap(_client.cookie);

    if (setCookies != null) {
      for (final raw in setCookies) {
        final pair = raw.split(';').first.trim();
        final idx = pair.indexOf('=');
        if (idx > 0) {
          final key = pair.substring(0, idx).trim();
          final value = pair.substring(idx + 1).trim();
          if (key.isNotEmpty) {
            cookieMap[key] = value;
          }
        }
      }
    }

    final cookieInfo = loginData['cookie_info'];
    final cookies = cookieInfo is Map ? cookieInfo['cookies'] : null;
    if (cookies is List) {
      for (final item in cookies) {
        if (item is Map &&
            item['name'] is String &&
            item['value'] is String &&
            (item['name'] as String).isNotEmpty) {
          cookieMap[item['name'] as String] = item['value'] as String;
        }
      }
    }

    if (cookieMap.isNotEmpty) {
      await _client.saveCookie(BiliClient.serializeCookieMap(cookieMap));
    }
  }

  Future<void> _saveRefreshTokenFromLoginData(Map<String, dynamic> data) async {
    final refreshToken =
        data['refresh_token'] ??
        (data['token_info'] is Map
            ? data['token_info']['refresh_token']
            : null);
    if (refreshToken is String && refreshToken.isNotEmpty) {
      await _client.saveRefreshToken(refreshToken);
    }
  }

  Future<Map<String, dynamic>> getQrcode() async {
    try {
      final res = await _client.dio.get(
        'https://passport.bilibili.com/x/passport-login/web/qrcode/generate',
      );
      if (res.data['code'] == 0) {
        return {
          'url': res.data['data']['url'],
          'qrcode_key': res.data['data']['qrcode_key'],
        };
      }
    } catch (e) {
      debugPrint('[AuthService] Failed to get QR code: $e');
    }
    return {};
  }

  Future<Map<String, dynamic>> queryCaptcha() async {
    try {
      final res = await _client.dio.get(
        'https://passport.bilibili.com/x/passport-login/captcha',
        queryParameters: {'source': 'main_web'},
      );
      if (res.data['code'] == 0) {
        return {'status': true, 'data': res.data['data']};
      }
      return {
        'status': false,
        'message': res.data['message'] ?? '获取验证码参数失败',
      };
    } catch (e) {
      return {'status': false, 'message': '验证码网络请求失败: $e'};
    }
  }

  Future<Map<String, dynamic>> sendWebSmsCode({
    required String tel,
    required String token,
    required String challenge,
    required String validate,
    required String seccode,
    int cid = 86,
  }) async {
    try {
      final res = await _client.dio.post(
        'https://passport.bilibili.com/x/passport-login/web/sms/send',
        data: FormData.fromMap({
          'cid': cid,
          'tel': tel,
          'source': 'main_web',
          'token': token,
          'challenge': challenge,
          'validate': validate,
          'seccode': seccode,
        }),
        options: Options(contentType: Headers.formUrlEncodedContentType),
      );
      if (res.data['code'] == 0) {
        return {'status': true, 'data': res.data['data']};
      }
      return {
        'status': false,
        'message': res.data['message'] ?? '发送短信验证码失败',
      };
    } catch (e) {
      return {'status': false, 'message': '发送短信网络错误: $e'};
    }
  }

  Future<Map<String, dynamic>> loginByWebSmsCode({
    required String tel,
    required String code,
    required String captchaKey,
    int cid = 86,
  }) async {
    try {
      final res = await _client.dio.post(
        'https://passport.bilibili.com/x/passport-login/web/login/sms',
        data: FormData.fromMap({
          'cid': cid,
          'tel': tel,
          'code': code,
          'captcha_key': captchaKey,
          'source': 'main_web',
          'keep': 'true',
        }),
        options: Options(contentType: Headers.formUrlEncodedContentType),
      );
      if (res.data['code'] == 0) {
        final data = (res.data['data'] ?? {}) as Map<String, dynamic>;
        await _mergeAndSaveLoginCookies(
          loginData: data,
          setCookies: res.headers['set-cookie'],
        );
        await _saveRefreshTokenFromLoginData(data);
        return {'status': true, 'data': data};
      }
      return {
        'status': false,
        'message': res.data['message'] ?? '短信登录失败',
      };
    } catch (e) {
      return {'status': false, 'message': '短信登录网络错误: $e'};
    }
  }

  Future<Map<String, dynamic>> pollQrcode(String qrcodeKey) async {
    try {
      final res = await _client.dio.get(
        'https://passport.bilibili.com/x/passport-login/web/qrcode/poll',
        queryParameters: {'qrcode_key': qrcodeKey},
      );
      if (res.data['code'] == 0) {
        final data = res.data['data'] as Map<String, dynamic>;
        if (data['code'] == 0) {
          await _mergeAndSaveLoginCookies(
            loginData: data,
            setCookies: res.headers['set-cookie'],
          );
          await _saveRefreshTokenFromLoginData(data);
        }
        return data;
      }
    } catch (e) {
      debugPrint('[AuthService] Poll QR code failed: $e');
    }
    return {'code': -1, 'message': '网络请求异常'};
  }
}
