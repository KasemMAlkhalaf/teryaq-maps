import 'package:http/http.dart' as http;

import '../../../core/api_client.dart';

export '../../../core/api_client.dart'
    show ApiException, Unauthenticated, apiBaseUrl;

/// Errors from sign-in/sign-up; same shape as every other API error.
typedef AuthException = ApiException;

class AppUser {
  const AppUser({required this.id, required this.name, required this.phone});

  factory AppUser.fromJson(Map<String, dynamic> json) => AppUser(
    id: json['id'] as int,
    name: json['name'] as String,
    phone: json['phone'] as String,
  );

  final int id;
  final String name;

  /// E.164, e.g. +963912345678.
  final String phone;
}

class AuthSession {
  const AuthSession({required this.user, required this.token});

  final AppUser user;
  final String token;
}

abstract class AuthApi {
  Future<AuthSession> register({
    required String name,
    required String phone,
    required String password,
  });
  Future<AuthSession> login({required String phone, required String password});
  Future<AppUser> me(String token);
  Future<void> logout(String token);
}

class HttpAuthApi implements AuthApi {
  HttpAuthApi({http.Client? client, String baseUrl = apiBaseUrl})
    : _api = ApiClient(client: client, baseUrl: baseUrl);

  final ApiClient _api;

  @override
  Future<AuthSession> register({
    required String name,
    required String phone,
    required String password,
  }) => _session('register', {
    'name': name,
    'phone': phone,
    'password': password,
  });

  @override
  Future<AuthSession> login({
    required String phone,
    required String password,
  }) => _session('login', {'phone': phone, 'password': password});

  @override
  Future<AppUser> me(String token) async {
    final body = await _api.send('GET', 'auth/me', token: token);
    return AppUser.fromJson(body['user'] as Map<String, dynamic>);
  }

  @override
  Future<void> logout(String token) async {
    await _api.send('POST', 'auth/logout', token: token);
  }

  Future<AuthSession> _session(String path, Map<String, String> data) async {
    final body = await _api.send('POST', 'auth/$path', data: data);
    return AuthSession(
      user: AppUser.fromJson(body['user'] as Map<String, dynamic>),
      token: body['token'] as String,
    );
  }
}
