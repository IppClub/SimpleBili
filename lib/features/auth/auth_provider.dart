import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/bili_client.dart';
import '../../core/watch_progress_store.dart';
import '../../shared/image_cache_manager.dart';
import '../favorite/favorite_provider.dart';
import '../feed/feed_cache.dart';
import '../feed/feed_provider.dart';
import '../search/search_provider.dart';
import 'auth_service.dart';

enum AuthStatus {
  initial,
  unauthenticated,
  loading,
  waitingScan,
  waitingConfirm,
  sendingSms,
  loggingIn,
  authenticated,
  qrcodeExpired,
  error,
}

enum LoginMethod { qrcode, cookie, sms }

class AuthState {
  final AuthStatus status;
  final LoginMethod loginMethod;
  final String? qrcodeUrl;
  final String? errorMessage;
  final String? captchaKey;
  final int smsCountdown;
  final String phone;

  const AuthState({
    required this.status,
    this.loginMethod = LoginMethod.sms,
    this.qrcodeUrl,
    this.errorMessage,
    this.captchaKey,
    this.smsCountdown = 0,
    this.phone = '',
  });

  AuthState copyWith({
    AuthStatus? status,
    LoginMethod? loginMethod,
    String? qrcodeUrl,
    bool clearQrcodeUrl = false,
    String? errorMessage,
    String? captchaKey,
    int? smsCountdown,
    String? phone,
    bool clearErrorMessage = false,
    bool clearCaptchaKey = false,
  }) {
    return AuthState(
      status: status ?? this.status,
      loginMethod: loginMethod ?? this.loginMethod,
      qrcodeUrl: clearQrcodeUrl ? null : (qrcodeUrl ?? this.qrcodeUrl),
      errorMessage: clearErrorMessage
          ? null
          : (errorMessage ?? this.errorMessage),
      captchaKey: clearCaptchaKey ? null : (captchaKey ?? this.captchaKey),
      smsCountdown: smsCountdown ?? this.smsCountdown,
      phone: phone ?? this.phone,
    );
  }
}

class AuthNotifier extends StateNotifier<AuthState> {
  final Ref _ref;
  final AuthService _authService;
  Timer? _pollTimer;
  Timer? _smsTimer;

  AuthNotifier(this._ref, this._authService)
    : super(const AuthState(status: AuthStatus.initial)) {
    _checkInitialLoginState();
  }

  Future<void> _checkInitialLoginState() async {
    final client = _ref.read(biliClientProvider);
    await client.init();
    if (!mounted) return;

    final hasSession =
        client.cookie.isNotEmpty && client.getCookieValue('SESSDATA') != null;
    if (!hasSession) {
      state = state.copyWith(status: AuthStatus.unauthenticated);
      return;
    }

    // 乐观放行：本地有有效凭证时立刻进入首页，不再阻塞在启动页等待 /nav 网络返回
    state = state.copyWith(status: AuthStatus.authenticated);

    // 后台异步校验登录态（同时顺便预热用户信息与 WBI 密钥），仅在明确失效时登出
    unawaited(_verifyCookieInBackground(client));
  }

  Future<void> _verifyCookieInBackground(BiliClient client) async {
    final result = await client.checkCookieStatus();
    if (!mounted) return;
    if (result == CookieCheckResult.invalid) {
      await logout();
    }
  }

  void setLoginMethod(LoginMethod method) {
    stopQrPolling();
    state = state.copyWith(
      loginMethod: method,
      status: AuthStatus.unauthenticated,
      clearQrcodeUrl: true,
      clearErrorMessage: true,
      clearCaptchaKey: true,
    );
  }

  void setPhone(String phone) {
    if (state.phone == phone) return;
    state = state.copyWith(phone: phone);
  }

  void stopQrPolling() {
    _pollTimer?.cancel();
    _pollTimer = null;
  }

  // --- 扫码登录 ---

  Future<void> startQrLogin() async {
    state = state.copyWith(
      status: AuthStatus.loading,
      clearErrorMessage: true,
    );
    stopQrPolling();

    final data = await _authService.getQrcode();
    if (!mounted) return;
    if (data.containsKey('url') && data.containsKey('qrcode_key')) {
      state = state.copyWith(
        status: AuthStatus.waitingScan,
        qrcodeUrl: data['url'] as String,
      );
      _startPolling(data['qrcode_key'] as String);
    } else {
      state = state.copyWith(
        status: AuthStatus.error,
        errorMessage: '获取登录二维码失败，请重试',
      );
    }
  }

  void _startPolling(String qrcodeKey) {
    _pollTimer = Timer.periodic(const Duration(seconds: 3), (timer) async {
      final res = await _authService.pollQrcode(qrcodeKey);
      if (!mounted) {
        timer.cancel();
        return;
      }
      final int code = (res['code'] as num?)?.toInt() ?? -1;

      if (code == 86101) {
        state = state.copyWith(status: AuthStatus.waitingScan);
      } else if (code == 86090) {
        state = state.copyWith(status: AuthStatus.waitingConfirm);
      } else if (code == 86038) {
        timer.cancel();
        state = state.copyWith(status: AuthStatus.qrcodeExpired);
      } else if (code == 0) {
        timer.cancel();
        await _ref.read(biliClientProvider).getCurrentUser(forceRefresh: true);
        if (!mounted) return;
        state = state.copyWith(status: AuthStatus.authenticated);
      } else {
        timer.cancel();
        state = state.copyWith(
          status: AuthStatus.error,
          errorMessage: res['message']?.toString() ?? '扫码登录失败',
        );
      }
    });
  }

  // --- Cookie 登录 ---

  Future<void> loginWithCookie({
    required String sessdata,
    required String biliJct,
    required String dedeUserId,
  }) async {
    state = state.copyWith(
      status: AuthStatus.loading,
      clearErrorMessage: true,
    );
    try {
      final client = _ref.read(biliClientProvider);
      final cookieString =
          'SESSDATA=$sessdata; bili_jct=$biliJct; DedeUserID=$dedeUserId';

      await client.saveCookie(cookieString);
      final result = await client.checkCookieStatus();
      if (!mounted) return;

      if (result == CookieCheckResult.valid) {
        state = state.copyWith(
          status: AuthStatus.authenticated,
          clearErrorMessage: true,
        );
      } else if (result == CookieCheckResult.networkError) {
        state = state.copyWith(
          status: AuthStatus.error,
          errorMessage: '网络连接失败，请稍后重试',
        );
      } else {
        await client.clearCookie();
        if (!mounted) return;
        state = state.copyWith(
          status: AuthStatus.error,
          errorMessage: 'Cookie 无效或已过期',
        );
      }
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(
        status: AuthStatus.error,
        errorMessage: '登录失败: $e',
      );
    }
  }

  // --- 短信登录 ---

  Future<Map<String, dynamic>> prepareCaptchaForUi() async {
    final captchaRes = await _authService.queryCaptcha();
    if (captchaRes['status'] != true) {
      return {
        'status': false,
        'message': captchaRes['message'] ?? '验证码初始化失败',
      };
    }
    return {
      'status': true,
      'token': captchaRes['data']?['token'],
      'gt': captchaRes['data']?['geetest']?['gt'],
      'challenge': captchaRes['data']?['geetest']?['challenge'],
    };
  }

  Future<void> sendSmsCode({
    required String phone,
    required String captchaToken,
    required String challenge,
    required String validate,
    required String seccode,
  }) async {
    state = state.copyWith(
      status: AuthStatus.sendingSms,
      clearErrorMessage: true,
    );
    final res = await _authService.sendWebSmsCode(
      tel: phone,
      token: captchaToken,
      challenge: challenge,
      validate: validate,
      seccode: seccode,
    );
    if (!mounted) return;
    if (res['status'] == true) {
      state = state.copyWith(
        status: AuthStatus.unauthenticated,
        captchaKey: res['data']?['captcha_key'] as String?,
        smsCountdown: 60,
      );
      _smsTimer?.cancel();
      _smsTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (!mounted) {
          timer.cancel();
          return;
        }
        final next = state.smsCountdown - 1;
        if (next <= 0) {
          timer.cancel();
          state = state.copyWith(smsCountdown: 0);
        } else {
          state = state.copyWith(smsCountdown: next);
        }
      });
      return;
    }
    state = state.copyWith(
      status: AuthStatus.error,
      errorMessage: res['message']?.toString() ?? '发送验证码失败',
    );
  }

  Future<void> loginWithSms({
    required String phone,
    required String code,
  }) async {
    if (state.captchaKey == null || state.captchaKey!.isEmpty) {
      state = state.copyWith(
        status: AuthStatus.error,
        errorMessage: '请先发送短信验证码',
      );
      return;
    }
    state = state.copyWith(
      status: AuthStatus.loggingIn,
      clearErrorMessage: true,
    );
    final res = await _authService.loginByWebSmsCode(
      tel: phone,
      code: code,
      captchaKey: state.captchaKey!,
    );
    if (!mounted) return;
    if (res['status'] == true) {
      final isValid = await _ref.read(biliClientProvider).checkCookieValid();
      if (!mounted) return;
      state = state.copyWith(
        status: isValid ? AuthStatus.authenticated : AuthStatus.error,
        errorMessage: isValid ? null : '登录后 Cookie 校验失败',
        clearErrorMessage: isValid,
      );
      return;
    }
    state = state.copyWith(
      status: AuthStatus.error,
      errorMessage: res['message']?.toString() ?? '短信登录失败',
    );
  }

  Future<void> logout() async {
    stopQrPolling();
    _smsTimer?.cancel();
    await _ref.read(biliClientProvider).clearCookie();
    await WatchProgressStore.clearAll();
    await FeedCache.clear();
    ImageCacheManager.instance.clearMemory();

    // 清理业务状态，防止换号后残留上一账号的数据
    _ref.invalidate(feedProvider);
    _ref.invalidate(favoriteListProvider);
    _ref.invalidate(searchProvider);

    state = state.copyWith(
      status: AuthStatus.unauthenticated,
      clearQrcodeUrl: true,
      clearCaptchaKey: true,
      smsCountdown: 0,
      clearErrorMessage: true,
    );
  }

  @override
  void dispose() {
    stopQrPolling();
    _smsTimer?.cancel();
    super.dispose();
  }
}

final authProvider = StateNotifierProvider<AuthNotifier, AuthState>((ref) {
  return AuthNotifier(ref, ref.read(authServiceProvider));
});
