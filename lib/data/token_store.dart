import 'package:shared_preferences/shared_preferences.dart';

abstract interface class TokenStorage {
  Future<String?> read();
  Future<void> save(String token);
  Future<void> clear();
}

/// L5 stores only the JWT, never credentials. Isolated for later replacement.
class TokenStore implements TokenStorage {
  static const key = 'auth_token';

  @override
  Future<String?> read() async =>
      (await SharedPreferences.getInstance()).getString(key);

  @override
  Future<void> save(String token) async {
    if (!await (await SharedPreferences.getInstance()).setString(key, token)) {
      throw StateError('Token was not saved');
    }
  }

  @override
  Future<void> clear() async {
    if (!await (await SharedPreferences.getInstance()).remove(key)) {
      throw StateError('Token was not removed');
    }
  }
}
