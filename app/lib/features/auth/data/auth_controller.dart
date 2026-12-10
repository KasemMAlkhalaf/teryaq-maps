import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'auth_api.dart';

/// Where the session token lives between launches.
abstract class TokenStore {
  Future<String?> read();
  Future<void> write(String? token);
}

/// Fine for web/dev. On phones, switch to flutter_secure_storage
/// (Keychain/Keystore) before release.
class PrefsTokenStore implements TokenStore {
  static const _key = 'auth.token';

  @override
  Future<String?> read() async =>
      (await SharedPreferences.getInstance()).getString(_key);

  @override
  Future<void> write(String? token) async {
    final prefs = await SharedPreferences.getInstance();
    token == null
        ? await prefs.remove(_key)
        : await prefs.setString(_key, token);
  }
}

/// App-wide sign-in state.
class AuthController extends ChangeNotifier {
  AuthController({required this.api, required this.store});

  final AuthApi api;
  final TokenStore store;

  AppUser? _user;
  String? _token;

  AppUser? get user => _user;
  String? get token => _token;
  bool get isSignedIn => _user != null;

  /// Restores the saved session, if it's still valid.
  Future<void> restore() async {
    final token = await store.read();
    if (token == null) return;
    try {
      _user = await api.me(token);
      _token = token;
      notifyListeners();
    } on Unauthenticated {
      await store.write(null);
    } catch (_) {
      // Offline: keep the token so we retry next launch, stay signed out.
    }
  }

  Future<void> login({required String phone, required String password}) async =>
      _start(await api.login(phone: phone, password: password));

  Future<void> register({
    required String name,
    required String phone,
    required String password,
  }) async =>
      _start(await api.register(name: name, phone: phone, password: password));

  Future<void> logout() async {
    final token = _token;
    _user = null;
    _token = null;
    notifyListeners();
    await store.write(null);
    if (token != null) {
      try {
        await api.logout(token);
      } catch (_) {
        // Signed out locally either way.
      }
    }
  }

  Future<void> _start(AuthSession session) async {
    _user = session.user;
    _token = session.token;
    await store.write(session.token);
    notifyListeners();
  }
}
