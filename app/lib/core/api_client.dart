import 'dart:convert';

import 'package:http/http.dart' as http;

/// Base URL of the Teryaq API. Override per build:
///   flutter run --dart-define=API_URL=http://10.0.2.2:8000   (Android emulator)
const apiBaseUrl = String.fromEnvironment(
  'API_URL',
  defaultValue: 'http://127.0.0.1:8000',
);

/// A request the server refused, with a message ready to show the user.
class ApiException implements Exception {
  const ApiException(this.message, {this.fieldErrors = const {}});

  final String message;

  /// First server validation message per field.
  final Map<String, String> fieldErrors;

  @override
  String toString() => message;
}

/// The token is no longer valid (logged out elsewhere, revoked, expired).
class Unauthenticated implements Exception {
  const Unauthenticated();
}

/// JSON over HTTP to the Teryaq API, with Arabic error messages.
class ApiClient {
  ApiClient({http.Client? client, this.baseUrl = apiBaseUrl})
    : _client = client ?? http.Client();

  final http.Client _client;
  final String baseUrl;

  Future<Map<String, dynamic>> send(
    String method,
    String path, {
    Map<String, Object?>? data,
    String? token,
    Map<String, String> headers = const {},
  }) async {
    final request = http.Request(method, Uri.parse('$baseUrl/api/$path'))
      ..headers.addAll({
        'Accept': 'application/json',
        'Content-Type': 'application/json',
        if (token != null) 'Authorization': 'Bearer $token',
        ...headers,
      });
    if (data != null) request.body = jsonEncode(data);

    final http.Response response;
    try {
      response = await http.Response.fromStream(
        await _client.send(request).timeout(const Duration(seconds: 15)),
      );
    } catch (_) {
      throw const ApiException('تعذّر الاتصال بالخادم. تحقق من الإنترنت.');
    }

    if (response.statusCode == 401) throw const Unauthenticated();
    Map<String, dynamic> body;
    try {
      body = response.body.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    } catch (_) {
      body = {};
    }

    final status = response.statusCode;
    if (status == 422) {
      final errors = (body['errors'] as Map<String, dynamic>? ?? {}).map(
        (field, messages) =>
            MapEntry(field, (messages as List).first.toString()),
      );
      throw ApiException(
        errors.values.firstOrNull ?? 'البيانات غير صحيحة.',
        fieldErrors: errors,
      );
    }
    if (status == 429) {
      throw const ApiException('محاولات كثيرة. انتظر دقيقة ثم حاول مجددًا.');
    }
    if (status == 404) throw const ApiException('الطلب غير موجود.');
    // 403/409 carry an Arabic explanation written for the user.
    if (status == 403 || status == 409) {
      throw ApiException(
        body['message'] as String? ?? 'لا يمكن تنفيذ الطلب الآن.',
      );
    }
    if (status >= 400) {
      throw const ApiException('حدث خطأ في الخادم. حاول لاحقًا.');
    }
    return body;
  }
}
