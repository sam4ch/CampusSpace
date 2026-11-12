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
import 'models/catalog_model.dart';
import 'models/booking_model.dart';
import 'data/room_repository.dart';
import 'data/booking_repository.dart';
import 'data/api_client.dart';
import 'data/http_room_repository.dart';
import 'data/http_booking_repository.dart';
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
    this.client,
    this.roomRepositoryFactory,
    this.bookingRepositoryFactory,
    this.roomRepository,
    this.bookingRepository,
  });
  final GoRouter? routerConfig;
  final AuthController? auth;
  final http.Client? client;
  final RoomRepository Function()? roomRepositoryFactory;
  final BookingRepository Function(RoomRepository)? bookingRepositoryFactory;
  final RoomRepository? roomRepository;
  final BookingRepository? bookingRepository;

  @override
  State<CampusSpaceRoot> createState() => _CampusSpaceRootState();
}

class _CampusSpaceRootState extends State<CampusSpaceRoot> {
  http.Client? _client;
  late final AuthController _auth;
  late final GoRouter _router;
  late final ApiClient _api;

  @override
  void initState() {
    super.initState();
    _client = widget.client ?? http.Client();
    if (widget.auth != null) {
      _auth = widget.auth!;
    } else {
      _auth = AuthController(
        AuthApi(ApiConfig.baseUrl, _client!),
        TokenStore(),
      );
    }
    _router = widget.routerConfig ?? createRouter(auth: _auth);
    _api = ApiClient(
      ApiConfig.baseUrl,
      _client!,
      tokenProvider: () => _auth.token,
      onUnauthorized: _auth.expire,
    );
    if (_auth.status == AuthStatus.restoring) unawaited(_auth.restore());
  }

  @override
  void dispose() {
    if (widget.routerConfig == null) _router.dispose();
    if (widget.auth == null) _auth.dispose();
    if (widget.client == null) _client?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ChangeNotifierProvider.value(
    value: _auth,
    child: Consumer<AuthController>(
      builder: (_, auth, _) => _SessionDataScope(
        key: ValueKey(auth.sessionVersion),
        authenticated: auth.isAuthenticated,
        roomRepository:
            widget.roomRepository ??
            widget.roomRepositoryFactory?.call() ??
            HttpRoomRepository(_api),
        bookingRepository: widget.bookingRepository,
        bookingRepositoryFactory: widget.bookingRepositoryFactory,
        api: _api,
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
    required this.api,
    this.bookingRepositoryFactory,
    this.roomRepository,
    this.bookingRepository,
  });
  final bool authenticated;
  final Widget child;
  final ApiClient api;
  final BookingRepository Function(RoomRepository)? bookingRepositoryFactory;
  final RoomRepository? roomRepository;
  final BookingRepository? bookingRepository;
  @override
  State<_SessionDataScope> createState() => _SessionDataScopeState();
}

class _SessionDataScopeState extends State<_SessionDataScope> {
  late final RoomRepository rooms = widget.roomRepository!;
  late final BookingRepository bookings =
      widget.bookingRepository ??
      widget.bookingRepositoryFactory?.call(rooms) ??
      HttpBookingRepository(widget.api);

  @override
  Widget build(BuildContext context) => MultiProvider(
    providers: [
      Provider<RoomRepository>.value(value: rooms),
      Provider<BookingRepository>.value(value: bookings),
      ChangeNotifierProvider(
        create: (_) {
          final model = CatalogModel(rooms);
          if (widget.authenticated) unawaited(model.search(''));
          return model;
        },
      ),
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
