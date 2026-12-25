import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../features/auth/auth_provider.dart';
import '../features/auth/login_page.dart';
import '../features/favorite/favorite_page.dart';
import '../features/feed/feed_page.dart';
import '../features/library/history_page.dart';
import '../features/library/toview_page.dart';
import '../features/player/player_page.dart';
import '../features/search/search_page.dart';
import '../features/up/up_space_page.dart';

final RouteObserver<PageRoute<dynamic>> appRouteObserver =
    RouteObserver<PageRoute<dynamic>>();

class RouterRefreshNotifier extends ChangeNotifier {
  late final StreamSubscription<dynamic> _sub;

  RouterRefreshNotifier(Stream<dynamic> stream) {
    _sub = stream.listen((_) => notifyListeners());
  }

  @override
  void dispose() {
    _sub.cancel();
    super.dispose();
  }
}

class _SplashPage extends StatelessWidget {
  const _SplashPage();

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'SimpleBili',
              style: TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.bold,
                color: Color(0xFFFB7299),
              ),
            ),
            SizedBox(height: 16),
            SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(
                strokeWidth: 2.5,
                color: Color(0xFFFB7299),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

final routerProvider = Provider<GoRouter>((ref) {
  final authNotifier = ref.read(authProvider.notifier);
  final refreshNotifier = RouterRefreshNotifier(authNotifier.stream);
  ref.onDispose(refreshNotifier.dispose);

  return GoRouter(
    initialLocation: '/splash',
    refreshListenable: refreshNotifier,
    observers: [appRouteObserver],
    routes: [
      GoRoute(
        path: '/splash',
        builder: (context, state) => const _SplashPage(),
      ),
      GoRoute(path: '/login', builder: (context, state) => const LoginPage()),
      GoRoute(path: '/', builder: (context, state) => const FeedPage()),
      GoRoute(path: '/search', builder: (context, state) => const SearchPage()),
      GoRoute(path: '/toview', builder: (context, state) => const ToViewPage()),
      GoRoute(
        path: '/history',
        builder: (context, state) => const HistoryPage(),
      ),
      GoRoute(
        path: '/up/:mid',
        builder: (context, state) {
          final mid = state.pathParameters['mid']!;
          return UpSpacePage(mid: mid);
        },
      ),
      GoRoute(
        path: '/player/:bvid',
        builder: (context, state) {
          final bvid = state.pathParameters['bvid']!;
          return PlayerPage(bvid: bvid);
        },
      ),
      GoRoute(
        path: '/favorite',
        builder: (context, state) => const FavoritePage(),
      ),
      GoRoute(
        path: '/favorite/:mediaId',
        builder: (context, state) {
          final mediaId = int.parse(state.pathParameters['mediaId']!);
          return FavoriteDetailPage(mediaId: mediaId);
        },
      ),
    ],
    redirect: (context, state) {
      final authState = ref.read(authProvider);
      final path = state.uri.path;

      if (authState.status == AuthStatus.initial) {
        return path == '/splash' ? null : '/splash';
      }

      final isAuth = authState.status == AuthStatus.authenticated;
      if (!isAuth && path != '/login') {
        return '/login';
      }
      if (isAuth && (path == '/login' || path == '/splash')) {
        return '/';
      }
      return null;
    },
  );
});
