import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:teryaq_app/core/syrian_phone.dart';
import 'package:teryaq_app/features/auth/data/auth_api.dart';
import 'package:teryaq_app/features/auth/data/auth_controller.dart';
import 'package:teryaq_app/features/auth/ui/auth_screen.dart';

class _Store implements TokenStore {
  String? token;

  @override
  Future<String?> read() async => token;

  @override
  Future<void> write(String? value) async => token = value;
}

http.Response _json(Object body, int status) =>
    http.Response.bytes(utf8.encode(jsonEncode(body)), status);

const _userJson = {'id': 7, 'name': 'قاسم', 'phone': '+963912345678'};

void main() {
  group('Syrian phone numbers', () {
    test('normalizes common formats', () {
      for (final input in [
        '0912345678',
        '912345678',
        '+963912345678',
        '00963912345678',
        '0912 345 678',
        '٠٩١٢٣٤٥٦٧٨',
      ]) {
        expect(normalizeSyrianPhone(input), '+963912345678', reason: input);
      }
    });

    test('rejects landlines and foreign numbers', () {
      for (final input in ['0112345678', '+962791234567', '09123', '']) {
        expect(normalizeSyrianPhone(input), isNull, reason: input);
      }
    });

    test('formats for display', () {
      expect(formatSyrianPhone('+963912345678'), '0912 345 678');
    });
  });

  group('HttpAuthApi', () {
    test('login sends JSON and parses the session', () async {
      late http.Request sent;
      final api = HttpAuthApi(
        baseUrl: 'http://api.test',
        client: MockClient((request) async {
          sent = request;
          return _json({'user': _userJson, 'token': 'abc'}, 200);
        }),
      );

      final session = await api.login(
        phone: '+963912345678',
        password: 'secret123',
      );

      expect(sent.url.toString(), 'http://api.test/api/auth/login');
      expect(sent.headers['Accept'], 'application/json');
      expect(jsonDecode(sent.body), {
        'phone': '+963912345678',
        'password': 'secret123',
      });
      expect(session.token, 'abc');
      expect(session.user.name, 'قاسم');
    });

    test('422 errors become per-field Arabic messages', () async {
      final api = HttpAuthApi(
        baseUrl: 'http://api.test',
        client: MockClient(
          (_) async => _json({
            'message': 'x',
            'errors': {
              'phone': ['يوجد حساب مسجّل بهذا الرقم.'],
            },
          }, 422),
        ),
      );

      expect(
        () => api.register(name: 'a', phone: '+963912345678', password: 'p'),
        throwsA(
          isA<AuthException>().having(
            (e) => e.fieldErrors['phone'],
            'phone error',
            'يوجد حساب مسجّل بهذا الرقم.',
          ),
        ),
      );
    });

    test('me sends the bearer token; 401 means signed out', () async {
      final api = HttpAuthApi(
        baseUrl: 'http://api.test',
        client: MockClient((request) async {
          expect(request.headers['Authorization'], 'Bearer old');
          return _json({'message': 'Unauthenticated.'}, 401);
        }),
      );
      expect(() => api.me('old'), throwsA(isA<Unauthenticated>()));
    });

    test('offline gives a friendly message', () async {
      final api = HttpAuthApi(
        baseUrl: 'http://api.test',
        client: MockClient((_) => throw http.ClientException('down')),
      );
      expect(
        () => api.login(phone: '+963912345678', password: 'x'),
        throwsA(isA<AuthException>()),
      );
    });
  });

  group('AuthController', () {
    test('restores a saved session and drops a revoked one', () async {
      var valid = true;
      final api = HttpAuthApi(
        baseUrl: 'http://api.test',
        client: MockClient(
          (_) async => valid
              ? _json({'user': _userJson}, 200)
              : _json({'message': 'Unauthenticated.'}, 401),
        ),
      );

      final store = _Store()..token = 'saved';
      final auth = AuthController(api: api, store: store);
      await auth.restore();
      expect(auth.user?.name, 'قاسم');

      valid = false;
      final auth2 = AuthController(api: api, store: store);
      await auth2.restore();
      expect(auth2.isSignedIn, isFalse);
      expect(store.token, isNull);
    });
  });

  testWidgets('sign-up form validates before calling the server', (
    tester,
  ) async {
    var calls = 0;
    final api = HttpAuthApi(
      baseUrl: 'http://api.test',
      client: MockClient((_) async {
        calls++;
        return _json({'user': _userJson, 'token': 't'}, 201);
      }),
    );
    final auth = AuthController(api: api, store: _Store());

    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: AuthScreen(auth: auth),
        ),
      ),
    );
    await tester.tap(find.text('حساب جديد'));
    await tester.pumpAndSettle();

    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'قاسم');
    await tester.enterText(fields.at(1), '0112345678');
    await tester.enterText(fields.at(2), 'abcdefgh');
    await tester.tap(find.text('إنشاء الحساب'));
    await tester.pumpAndSettle();

    expect(
      find.text('أدخل رقم موبايل سوري صحيح، مثل 0912345678.'),
      findsOneWidget,
    );
    expect(
      find.text('كلمة المرور يجب أن تحتوي على أحرف وأرقام معًا.'),
      findsOneWidget,
    );
    expect(calls, 0);

    await tester.enterText(fields.at(1), '0912 345 678');
    await tester.enterText(fields.at(2), 'secret123');
    await tester.tap(find.text('إنشاء الحساب'));
    await tester.pumpAndSettle();

    expect(calls, 1);
    expect(auth.user?.phone, '+963912345678');
  });
}
