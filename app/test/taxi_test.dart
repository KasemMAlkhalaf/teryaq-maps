import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';

import 'package:flutter_map/flutter_map.dart';
import 'package:teryaq_app/features/maps/data/routing_service.dart';
import 'package:teryaq_app/features/maps/models/route.dart';
import 'package:teryaq_app/features/taxi/ui/chat_screen.dart';
import 'package:teryaq_app/features/taxi/ui/driver_nav_screen.dart';
import 'package:teryaq_app/core/api_client.dart';
import 'package:teryaq_app/features/maps/data/location_service.dart';
import 'package:teryaq_app/features/taxi/data/taxi_api.dart';
import 'package:teryaq_app/features/taxi/models/ride.dart';
import 'package:teryaq_app/features/taxi/ui/driver_screen.dart';

import 'taxi_fakes.dart';

void main() {
  group('Ride.fromJson', () {
    test('parses the rider view with driver and ETA', () {
      final ride = Ride.fromJson({
        'id': 3,
        'status': 'accepted',
        'pickup': {'lat': 33.51, 'lng': 36.30, 'label': 'موقعك الحالي'},
        'dropoff': {'lat': 33.52, 'lng': 36.29, 'label': 'قلعة دمشق'},
        'distance_m': 3000,
        'duration_s': 600,
        'fare': 1250,
        'currency': 'ل.س',
        'rating': null,
        'cancelled_by': null,
        'driver_eta_s': 240,
        'driver': {
          'name': 'أبو سامر',
          'phone': '+963933000111',
          'company': null,
          'vehicle': {
            'make': 'كيا',
            'model': 'ريو',
            'color': 'أصفر',
            'plate': 'دمشق 1',
          },
          'rating': {'average': 4.5, 'count': 2},
          'location': {'lat': 33.5, 'lng': 36.3},
        },
      });

      expect(ride.status, RideStatus.accepted);
      expect(ride.status.isActive, isTrue);
      expect(ride.driverEta, const Duration(minutes: 4));
      expect(ride.driver!.vehicle.description, 'كيا ريو · أصفر');
      expect(ride.driver!.location, const LatLng(33.5, 36.3));
      expect(formatFare(ride.fare, ride.currency), '1,250 ل.س');
    });

    test('in_progress maps to inProgress; finished rides are not active', () {
      expect(RideStatus.fromJson('in_progress'), RideStatus.inProgress);
      expect(RideStatus.completed.isActive, isFalse);
      expect(RideStatus.cancelled.isActive, isFalse);
    });
  });

  group('HttpTaxiApi', () {
    test('sends the token and server-side trip points', () async {
      late http.Request sent;
      final api = HttpTaxiApi(
        token: () => 'tok',
        baseUrl: 'http://api.test',
        client: MockClient((request) async {
          sent = request;
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'quote': {
                  'distance_m': 3000,
                  'duration_s': 600,
                  'fare': 140,
                  'currency': 'ل.س',
                },
              }),
            ),
            200,
          );
        }),
      );

      final quote = await api.quote(
        const LatLng(33.51, 36.30),
        const LatLng(33.52, 36.29),
      );

      expect(sent.url.toString(), 'http://api.test/api/taxi/quote');
      expect(sent.headers['Authorization'], 'Bearer tok');
      expect(jsonDecode(sent.body), {
        'pickup': {'lat': 33.51, 'lng': 36.30},
        'dropoff': {'lat': 33.52, 'lng': 36.29},
      });
      expect(quote.fare, 140);
    });

    test('shows the server explanation on conflicts', () async {
      final api = HttpTaxiApi(
        token: () => 'tok',
        baseUrl: 'http://api.test',
        client: MockClient(
          (_) async => http.Response.bytes(
            utf8.encode(
              jsonEncode({'message': 'الطلب أخدو سائق تاني أو انلغى.'}),
            ),
            409,
          ),
        ),
      );

      expect(
        () => api.acceptRide(1),
        throwsA(
          isA<ApiException>().having(
            (e) => e.message,
            'message',
            'الطلب أخدو سائق تاني أو انلغى.',
          ),
        ),
      );
    });

    test('signed out means no request at all', () {
      final api = HttpTaxiApi(
        token: () => null,
        client: MockClient((_) async => fail('should not send')),
      );
      expect(() => api.currentRide(), throwsA(isA<Unauthenticated>()));
    });
  });

  group('DriverScreen', () {
    final routing = _FakeRouting();
    Widget screen(FakeTaxiApi api, {LocationService? location}) => MaterialApp(
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: DriverScreen(
        api: api,
        locationService: location ?? _FakeLocation(),
        routingService: routing,
        showTiles: false,
        pollInterval: null,
      ),
    );

    DriverProfile approved() => const DriverProfile(
      status: DriverStatus.approved,
      vehicle: Vehicle(
        make: 'كيا',
        model: 'ريو',
        color: 'أصفر',
        plate: 'دمشق 123456',
      ),
    );

    testWidgets('no GPS: goes online from a test spot in Damascus', (
      tester,
    ) async {
      final api = FakeTaxiApi()..profile = approved();
      await tester.pumpWidget(screen(api, location: _NoLocation()));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(api.online, isTrue);
      expect(find.textContaining('موقع تجريبي'), findsOneWidget);
    });

    testWidgets('apply with a vehicle, then wait for approval', (tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = FakeTaxiApi();
      await tester.pumpWidget(screen(api));
      await tester.pumpAndSettle();

      final fields = find.byType(TextFormField);
      await tester.tap(find.text('إرسال الطلب'));
      await tester.pumpAndSettle();
      expect(find.text('هالحقل مطلوب.'), findsNWidgets(4));

      await tester.enterText(fields.at(0), 'كيا');
      await tester.enterText(fields.at(1), 'ريو');
      await tester.enterText(fields.at(2), 'أصفر');
      await tester.enterText(fields.at(3), 'دمشق 777');
      await tester.tap(find.text('إرسال الطلب'));
      await tester.pumpAndSettle();
      expect(find.text('هاللوحة مسجّلة لسائق تاني.'), findsOneWidget);

      await tester.enterText(fields.at(3), 'دمشق 888');
      await tester.tap(find.text('إرسال الطلب'));
      await tester.pumpAndSettle();
      expect(find.textContaining('استلمنا طلبك'), findsOneWidget);
    });

    testWidgets('go online, accept a request and finish the trip', (
      tester,
    ) async {
      final api = FakeTaxiApi()
        ..profile = const DriverProfile(
          status: DriverStatus.approved,
          vehicle: Vehicle(
            make: 'كيا',
            model: 'ريو',
            color: 'أصفر',
            plate: 'دمشق 123456',
          ),
        )
        ..nearby = [nearbyRequest()];
      await tester.pumpWidget(screen(api));
      await tester.pumpAndSettle();
      expect(find.text('ما عم تستقبل طلبات'), findsOneWidget);

      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(api.online, isTrue);
      expect(find.text('يبعد 850 م'), findsOneWidget);

      await tester.tap(find.text('قبول'));
      await tester.pumpAndSettle();
      expect(find.text('روح لعند الراكب'), findsOneWidget);
      expect(find.text('سلمى'), findsOneWidget);

      // Chat with the rider: quick reply, then the rider answers.
      await tester.tap(find.byTooltip('راسل الراكب'));
      await tester.pumpAndSettle();
      expect(find.textContaining('ما في رسائل لسا'), findsOneWidget);
      await tester.tap(find.widgetWithText(ActionChip, 'أنا بالطريق'));
      await tester.pumpAndSettle();
      expect(api.sent, ['أنا بالطريق']);
      Navigator.of(tester.element(find.byType(RideChatScreen))).pop();
      await tester.pumpAndSettle();

      // Directions to the rider open inside the app, with the road drawn.
      await tester.tap(find.text('الطريق للراكب'));
      await tester.pumpAndSettle();
      expect(find.byType(DriverNavScreen), findsOneWidget);
      expect(routing.lastFrom, const LatLng(33.515, 36.30));
      expect(routing.lastTo, nearbyRequest().pickup.location);
      expect(find.byType(PolylineLayer), findsOneWidget);
      expect(find.textContaining(' · '), findsOneWidget);
      Navigator.of(tester.element(find.byType(DriverNavScreen))).pop();
      await tester.pumpAndSettle();

      await tester.tap(find.text('وصلت للراكب'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('بدء الرحلة'));
      await tester.pumpAndSettle();
      expect(find.text('بالطريق للوجهة'), findsOneWidget);
      expect(find.text('ما بقدر آخدها'), findsNothing);

      await tester.tap(find.text('إنهاء الرحلة'));
      await tester.pumpAndSettle();
      expect(find.text('خلصت الرحلة. استلم 140 ل.س.'), findsOneWidget);
      expect(find.textContaining('ما في طلبات قريبة'), findsOneWidget);
    });
  });
}

class _FakeLocation implements LocationService {
  @override
  Future<void> ensureAccess() async {}

  @override
  Future<Position> current() async => Position(
    latitude: 33.515,
    longitude: 36.30,
    timestamp: DateTime(2026),
    accuracy: 5,
    altitude: 0,
    altitudeAccuracy: 0,
    heading: 0,
    headingAccuracy: 0,
    speed: 0,
    speedAccuracy: 0,
  );

  @override
  Stream<Position> positions() => const Stream.empty();
}

class _NoLocation extends _FakeLocation {
  @override
  Future<void> ensureAccess() async =>
      throw const LocationUnavailable('لم يتم السماح بالوصول إلى الموقع.');
}

class _FakeRouting implements RoutingService {
  LatLng? lastFrom;
  LatLng? lastTo;

  @override
  Future<RouteResult> route(LatLng from, LatLng to, TravelMode mode) async {
    lastFrom = from;
    lastTo = to;
    return RouteResult(
      mode: mode,
      points: [from, to],
      distanceMeters: 2400,
      duration: const Duration(minutes: 8),
    );
  }
}
