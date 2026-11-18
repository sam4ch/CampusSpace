import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../data/auth_api.dart';
import '../data/result.dart';
import '../data/token_store.dart';

enum AuthStatus { restoring, signedOut, signedIn, retry }

class AuthController extends ChangeNotifier {
  AuthController(this.api, this.tokens);
  final AuthApi api;
  final TokenStorage tokens;
  AuthStatus _status = AuthStatus.restoring;
  AuthStatus get status => _status;
  AuthUser? _user;
  AuthUser? get user => _user;
  String? _token;
  String? get token => _token;
  bool get isAuthenticated => _status == AuthStatus.signedIn;
  bool _busy = false;
  bool get isBusy => _busy;
  bool _disposed = false;
  String? _error;
  String? get error => _error;
  int _sessionVersion = 0;
  int get sessionVersion => _sessionVersion;
  static const storageError =
      'Не удалось обновить сохранённый вход. Повторите попытку';

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> restore() async {
    if (_busy || _disposed) return;
    _busy = true;
    _status = AuthStatus.restoring;
    _error = null;
    _notify();
    try {
      final stored = await tokens.read();
      if (_disposed) return;
      if (stored == null || stored.isEmpty) {
        _signedOut();
        return;
      }
      switch (await api.me(stored)) {
        case Ok(:final value):
          if (_disposed) return;
          if (value == null) {
            await tokens.clear();
            _signedOut();
          } else {
            _signedIn(AuthSession(stored, value));
          }
        case Err(:final msg):
          _status = AuthStatus.retry;
          _error = msg; // Keep persisted token on a temporary outage.
      }
    } on PlatformException {
      _restoreStorageFailed();
    } on StateError {
      _restoreStorageFailed();
    } on TypeError {
      _restoreStorageFailed();
    } finally {
      _busy = false;
      _notify();
    }
  }

  void _restoreStorageFailed() {
    _status = AuthStatus.retry;
    _error = storageError;
  }

  Future<Result<void>> login(String email, String password) =>
      _authenticate(() => api.login(email, password));
  Future<Result<void>> register(
    String email,
    String password,
    String name, {
    String studyGroup = '',
  }) => _authenticate(
    () => api.register(email, password, name, studyGroup: studyGroup),
  );

  Future<Result<void>> _authenticate(
    Future<Result<AuthSession>> Function() request,
  ) async {
    if (_busy || _disposed) {
      return const Err('Дождитесь завершения текущего запроса');
    }
    _busy = true;
    _notify();
    try {
      switch (await request()) {
        case Err(:final msg):
          return Err(msg);
        case Ok(:final value):
          if (_disposed) return const Err('Экран закрыт');
          await tokens.save(value.token);
          if (_disposed) return const Err('Экран закрыт');
          _signedIn(value);
          return const Ok(null);
      }
    } on PlatformException {
      return const Err(storageError);
    } on StateError {
      return const Err(storageError);
    } finally {
      _busy = false;
      _notify();
    }
  }

  Future<Result<void>> logout() async {
    if (_busy || _disposed) {
      return const Err('Дождитесь завершения текущего запроса');
    }
    _busy = true;
    _notify();
    try {
      await tokens.clear();
      _signedOut();
      return const Ok(null);
    } on PlatformException {
      return const Err(storageError);
    } on StateError {
      return const Err(storageError);
    } finally {
      _busy = false;
      _notify();
    }
  }

  Future<void>? _expiring;
  Future<void> expire(String rejectedToken) {
    if (_disposed || _token != rejectedToken) return Future.value();
    return _expiring ??= _expire().whenComplete(() => _expiring = null);
  }

  Future<void> _expire() async {
    _busy = true;
    _signedOut();
    _notify();
    try {
      await tokens.clear();
    } on PlatformException {
      _restoreStorageFailed();
    } on StateError {
      _restoreStorageFailed();
    } finally {
      _busy = false;
      _notify();
    }
  }

  void _signedIn(AuthSession session) {
    _token = session.token;
    _user = session.user;
    _error = null;
    _status = AuthStatus.signedIn;
    _sessionVersion++;
  }

  void _signedOut() {
    _token = null;
    _user = null;
    _error = null;
    _status = AuthStatus.signedOut;
    _sessionVersion++;
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
