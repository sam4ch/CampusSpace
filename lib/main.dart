import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';

import 'data/api_config.dart';
import 'data/auth_api.dart';
import 'data/token_store.dart';
import 'models/auth_controller.dart';
import 'models/room_model.dart';
import 'models/booking_model.dart';
import 'data/room_repository.dart';
import 'data/booking_repository.dart';
import 'data/mock_room_repository.dart';
import 'data/mock_booking_repository.dart';
import 'data/mock_settings.dart';
import 'router.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const CampusSpaceRoot());
}

/// Composition root: auth is real; collection repositories switch in L5 task 5.
class CampusSpaceRoot extends StatefulWidget {
  const CampusSpaceRoot({
    super.key,
    this.routerConfig,
    this.auth,
    this.settings,
    this.roomRepository,
    this.bookingRepository,
  });
  final GoRouter? routerConfig;
  final AuthController? auth;
  final MockSettings? settings;
  final RoomRepository? roomRepository;
  final BookingRepository? bookingRepository;

  @override
  State<CampusSpaceRoot> createState() => _CampusSpaceRootState();
}

class _CampusSpaceRootState extends State<CampusSpaceRoot> {
  http.Client? _client;
  late final AuthController _auth;
  late final GoRouter _router;

  @override
  void initState() {
    super.initState();
    if (widget.auth != null) {
      _auth = widget.auth!;
    } else {
      _client = http.Client();
      _auth = AuthController(
        AuthApi(ApiConfig.baseUrl, _client!),
        TokenStore(),
      );
    }
    _router = widget.routerConfig ?? createRouter(auth: _auth);
    if (_auth.status == AuthStatus.restoring) unawaited(_auth.restore());
  }

  @override
  void dispose() {
    if (widget.routerConfig == null) _router.dispose();
    if (widget.auth == null) _auth.dispose();
    _client?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ChangeNotifierProvider.value(
    value: _auth,
    child: Consumer<AuthController>(
      builder: (_, auth, _) => _SessionDataScope(
        key: ValueKey(auth.sessionVersion),
        authenticated: auth.isAuthenticated,
        settings: widget.settings,
        roomRepository: widget.roomRepository,
        bookingRepository: widget.bookingRepository,
        child: CampusSpaceApp(routerConfig: _router),
      ),
    ),
  );
}

/// Recreate collection state on login/logout, so accounts cannot share memory.
class _SessionDataScope extends StatefulWidget {
  const _SessionDataScope({
    super.key,
    required this.authenticated,
    required this.child,
    this.settings,
    this.roomRepository,
    this.bookingRepository,
  });
  final bool authenticated;
  final Widget child;
  final MockSettings? settings;
  final RoomRepository? roomRepository;
  final BookingRepository? bookingRepository;
  @override
  State<_SessionDataScope> createState() => _SessionDataScopeState();
}

class _SessionDataScopeState extends State<_SessionDataScope> {
  late final MockSettings settings = widget.settings ?? MockSettings();
  late final RoomRepository rooms =
      widget.roomRepository ?? MockRoomRepository(settings);
  late final BookingRepository bookings =
      widget.bookingRepository ?? MockBookingRepository(settings, rooms);

  @override
  Widget build(BuildContext context) => MultiProvider(
    providers: [
      Provider<MockSettings>.value(value: settings),
      Provider<RoomRepository>.value(value: rooms),
      Provider<BookingRepository>.value(value: bookings),
      ChangeNotifierProvider(
        create: (_) {
          final model = RoomModel(rooms);
          if (widget.authenticated) unawaited(model.load());
          return model;
        },
      ),
      ChangeNotifierProvider(
        create: (_) {
          final model = BookingModel(bookings);
          if (widget.authenticated) unawaited(model.load());
          return model;
        },
      ),
    ],
    child: widget.child,
  );
}

class CampusSpaceApp extends StatelessWidget {
  const CampusSpaceApp({super.key, required this.routerConfig});
  final GoRouter routerConfig;

  @override
  Widget build(BuildContext context) => MaterialApp.router(
    title: 'CampusSpace',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF246A73)),
      inputDecorationTheme: const InputDecorationTheme(
        border: OutlineInputBorder(),
      ),
    ),
    routerConfig: routerConfig,
  );
}
