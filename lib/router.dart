import 'package:go_router/go_router.dart';

import 'models/auth_controller.dart';
import 'screens/session_screen.dart';

import 'screens/booking_detail_screen.dart';
import 'screens/booking_form_screen.dart';
import 'screens/favorites_screen.dart';
import 'screens/login_screen.dart';
import 'screens/my_bookings_screen.dart';
import 'screens/not_found_screen.dart';
import 'screens/profile_screen.dart';
import 'screens/registration_screen.dart';
import 'screens/room_catalog_screen.dart';
import 'screens/room_detail_screen.dart';
import 'widgets/app_shell.dart';

// Built once by the composition root; session changes refresh the guard.
GoRouter createRouter({
  required AuthController auth,
  String initialLocation = '/rooms',
}) => GoRouter(
  initialLocation: initialLocation,
  refreshListenable: auth,
  redirect: (context, state) {
    final path = state.uri.path;
    if (auth.status == AuthStatus.restoring ||
        auth.status == AuthStatus.retry) {
      return path == '/session' ? null : '/session';
    }
    final authPage = path == '/login' || path == '/register';
    if (!auth.isAuthenticated) return authPage ? null : '/login';
    return authPage || path == '/session' ? '/rooms' : null;
  },
  errorBuilder: (context, state) => const NotFoundScreen(),
  routes: [
    GoRoute(
      path: '/session',
      builder: (context, state) => const SessionScreen(),
    ),
    GoRoute(path: '/login', builder: (context, state) => const LoginScreen()),
    GoRoute(
      path: '/register',
      builder: (context, state) => const RegistrationScreen(),
    ),
    StatefulShellRoute.indexedStack(
      builder: (context, state, navigationShell) =>
          AppShell(navigationShell: navigationShell),
      branches: [
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/rooms',
              builder: (context, state) => const RoomCatalogScreen(),
              routes: roomRoutes(),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/bookings',
              builder: (context, state) => const MyBookingsScreen(),
              routes: [
                GoRoute(
                  path: ':id',
                  builder: (context, state) =>
                      BookingDetailScreen(id: state.pathParameters['id']!),
                ),
              ],
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/favorites',
              builder: (context, state) => const FavoritesScreen(),
              routes: roomRoutes(),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/profile',
              builder: (context, state) => const ProfileScreen(),
            ),
          ],
        ),
      ],
    ),
  ],
);

// Catalog and favorites share the same detail/form flow in their own stacks.
List<RouteBase> roomRoutes() => [
  GoRoute(
    path: ':id',
    builder: (context, state) =>
        RoomDetailScreen(id: state.pathParameters['id']!),
    routes: [
      GoRoute(
        path: 'booking',
        builder: (context, state) =>
            BookingFormScreen(roomId: state.pathParameters['id']!),
      ),
    ],
  ),
];
