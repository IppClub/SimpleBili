import 'dart:io';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:flutter/foundation.dart';

/// B 站国内域名默认直连，避免系统/环境变量代理（如本地代理端口）导致
/// TLS 握手断开（HandshakeException）或高清视频/图片拉流变慢。
bool isBiliDirectHost(String host) {
  final h = host.toLowerCase();
  return h == 'bilibili.com' ||
      h.endsWith('.bilibili.com') ||
      h.endsWith('.hdslb.com') ||
      h.endsWith('.bilivideo.com') ||
      h.endsWith('.bilivideo.cn') ||
      h.endsWith('.biliapi.net') ||
      h.endsWith('.biliapi.com') ||
      h.endsWith('.bilicdn1.com');
}

void configureBiliDioAdapter(Dio dio) {
  if (kIsWeb) return;
  dio.httpClientAdapter = IOHttpClientAdapter(
    createHttpClient: () {
      final client = HttpClient();
      client.idleTimeout = const Duration(seconds: 15);
      client.connectionTimeout = const Duration(seconds: 10);
      client.findProxy = (Uri uri) {
        if (isBiliDirectHost(uri.host)) {
          return 'DIRECT';
        }
        return HttpClient.findProxyFromEnvironment(uri);
      };
      return client;
    },
  );
}
