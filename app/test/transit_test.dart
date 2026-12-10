import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';

import 'package:teryaq_app/features/maps/data/location_service.dart';
import 'package:teryaq_app/features/transit/models/transit.dart';
import 'package:teryaq_app/features/transit/ui/intercity_screen.dart';
import 'package:teryaq_app/features/transit/ui/tracker_screen.dart';

import 'transit_fakes.dart';

Widget _wrap(Widget child) => MaterialApp(
  locale: const Locale('ar'),
  supportedLocales: const [Locale('ar')],
  localizationsDelegates: GlobalMaterialLocalizations.delegates,
  home: child,
);

void main() {
  group('models', () {
    test('times stay in Syria time and overnight trips are flagged', () {
      expect(clockOf('2026-11-14T23:05:00+03:00'), '23:05');
      final trip = IntercityTrip.fromJson({
        'line': {'id': 1, 'name': 'x', 'type': 'intercity', 'fare': 1},
        'from_stop': 'a',
        'to_stop': 'b',
        'departs_at': '2026-11-14T23:00:00+03:00',
        'arrives_at': '2026-11-15T04:30:00+03:00',
        'duration_min': 330,
        'price': 700,
      });
      expect(trip.nextDay, isTrue);
      expect(trip.line.type, TransitType.intercity);
    });

    test('line colors come from hex', () {
      final line = TransitLineSummary.fromJson({
        'id': 1,
        'name': 'x',
        'type': 'microbus',
        'color': '#E65100',
        'fare': 50,
      });
      expect(line.color, const Color(0xFFE65100));
      expect(line.type.label, 'سرفيس');
    });
  });

  testWidgets('intercity search lists trips with times and price', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      _wrap(
        IntercityScreen(api: FakeTransitApi(), today: DateTime(2026, 11, 14)),
      ),
    );
    await tester.pumpAndSettle();

    // "From" defaults to Damascus; pick Aleppo as destination.
    await tester.tap(find.byType(DropdownButtonFormField<String>).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('حلب').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('ابحث'));
    await tester.pumpAndSettle();

    expect(find.text('23:00'), findsOneWidget);
    expect(find.text('04:30'), findsOneWidget);
    expect(find.text(' +1'), findsOneWidget);
    expect(find.text('700 ل.س'), findsOneWidget);
    expect(find.text('33 مقعد'), findsOneWidget);
  });

  testWidgets('tracker checks the code, then sends the location', (
    tester,
  ) async {
    final api = FakeTransitApi();
    await tester.pumpWidget(
      _wrap(
        TrackerScreen(
          api: api,
          locationService: _FakeLocation(),
          sendEvery: const Duration(hours: 1),
        ),
      ),
    );

    await tester.enterText(find.byType(TextField), 'nope');
    await tester.tap(find.text('تأكيد'));
    await tester.pumpAndSettle();
    expect(find.textContaining('رمز التتبع غير صحيح'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'abcd-2345');
    await tester.tap(find.text('تأكيد'));
    await tester.pumpAndSettle();
    expect(find.text('مزة جبل – كراجات'), findsOneWidget);

    await tester.tap(find.text('بدء الإرسال'));
    await tester.pumpAndSettle();
    expect(api.sentLocations, hasLength(1));
    expect(find.textContaining('عم نبعت الموقع'), findsOneWidget);

    await tester.tap(find.text('إيقاف الإرسال'));
    await tester.pumpAndSettle();
    expect(find.text('الإرسال متوقف'), findsOneWidget);
  });
}

class _FakeLocation implements LocationService {
  @override
  Future<void> ensureAccess() async {}

  @override
  Future<Position> current() async => Position(
    latitude: 33.51,
    longitude: 36.28,
    timestamp: DateTime(2026),
    accuracy: 5,
    altitude: 0,
    altitudeAccuracy: 0,
    heading: 0,
    headingAccuracy: 0,
    speed: 8,
    speedAccuracy: 0,
  );

  @override
  Stream<Position> positions() => const Stream.empty();
}
