import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../pages/discover_page.dart';
import '../pages/favorites_page.dart';
import '../pages/forgot_password_page.dart';
import '../pages/history_page.dart';
import '../pages/login_page.dart';
import '../pages/not_found_page.dart';
import '../pages/player_page.dart';
import '../pages/profile_page.dart';
import '../pages/register_page.dart';
import '../pages/torrent_detail_page.dart';
import '../widgets/app_shell.dart';

final GoRouter appRouter = GoRouter(
  initialLocation: '/',
  routes: [
    StatefulShellRoute.indexedStack(
      builder: (context, state, navigationShell) => AppShell(navigationShell: navigationShell),
      branches: [
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/',
              builder: (context, state) => const DiscoverPage(sort: 'newest'),
            ),
            GoRoute(
              path: '/search',
              builder: (context, state) {
                final query = state.uri.queryParameters['q'] ?? '';
                final category = state.uri.queryParameters['category'];
                final sort = state.uri.queryParameters['sort'] ?? (query.trim().isEmpty ? 'newest' : 'relevance');
                return DiscoverPage(
                  key: ValueKey('discover-${state.uri.toString()}'),
                  query: query,
                  category: (category == null || category.isEmpty) ? null : category,
                  sort: sort,
                );
              },
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/favorites',
              builder: (context, state) => const FavoritesPage(),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/profile',
              builder: (context, state) => const ProfilePage(),
            ),
          ],
        ),
      ],
    ),
    GoRoute(
      path: '/torrent/:hash',
      builder: (context, state) => TorrentDetailPage(infoHash: state.pathParameters['hash'] ?? ''),
    ),
    GoRoute(
      path: '/watch/:hash',
      builder: (context, state) => PlayerPage(
        infoHash: state.pathParameters['hash'] ?? '',
        fileIndex: int.tryParse(state.uri.queryParameters['file'] ?? '') ?? 0,
      ),
    ),
    GoRoute(
      path: '/history',
      builder: (context, state) => const HistoryPage(),
    ),
    GoRoute(
      path: '/login',
      builder: (context, state) => LoginPage(
        next: state.uri.queryParameters['next'],
        initialEmail: state.uri.queryParameters['email'],
      ),
    ),
    GoRoute(
      path: '/register',
      builder: (context, state) => RegisterPage(next: state.uri.queryParameters['next']),
    ),
    GoRoute(
      path: '/forgot-password',
      builder: (context, state) => ForgotPasswordPage(initialEmail: state.uri.queryParameters['email']),
    ),
  ],
  errorBuilder: (context, state) => const NotFoundPage(),
);
