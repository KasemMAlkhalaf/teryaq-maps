import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import 'package:teryaq_app/features/taxi/ui/chat_screen.dart';
import 'package:teryaq_app/app.dart';
import 'package:teryaq_app/features/auth/data/auth_api.dart';
import 'package:teryaq_app/features/auth/data/auth_controller.dart';
import 'package:teryaq_app/core/arabic_text.dart';
import 'package:teryaq_app/features/maps/data/location_service.dart';
import 'package:teryaq_app/features/maps/data/place_details_service.dart';
import 'package:teryaq_app/features/maps/data/places_repository.dart';
import 'package:teryaq_app/features/maps/data/reviews_repository.dart';
import 'package:teryaq_app/features/maps/data/routing_service.dart';
import 'package:teryaq_app/features/maps/models/place.dart';
import 'package:teryaq_app/features/maps/models/place_extras.dart';
import 'package:teryaq_app/features/maps/models/route.dart';
import 'package:teryaq_app/features/taxi/data/ride_controller.dart';
import 'package:teryaq_app/features/taxi/data/taxi_api.dart';
import 'package:teryaq_app/features/taxi/models/ride.dart';
import 'package:teryaq_app/features/transit/ui/transit_widgets.dart';

import 'taxi_fakes.dart';
import 'transit_fakes.dart';

void main() {
  group('normalizeArabic', () {
    test('unifies letter variants and strips diacritics', () {
      expect(normalizeArabic('الأُمَوي'), normalizeArabic('الاموي'));
      expect(normalizeArabic('ساحة'), 'ساحه');
      expect(normalizeArabic('مشفى'), 'مشفي');
    });
  });

  group('InMemoryPlacesRepository', () {
    final repo = InMemoryPlacesRepository();

    test('matches queries typed without hamza', () async {
      final results = await repo.search(query: 'الاموي');
      expect(results.map((p) => p.id), contains('umayyad-mosque'));
    });

    test('filters by category', () async {
      final results = await repo.search(category: PlaceCategory.hospital);
      expect(results, isNotEmpty);
      expect(
        results.every((p) => p.category == PlaceCategory.hospital),
        isTrue,
      );
    });
  });

  testWidgets('searching shows matching places', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    expect(find.text('معالم'), findsOneWidget);

    await tester.tap(find.byType(SearchBar));
    await tester.enterText(find.byType(SearchBar), 'قلعة');
    await tester.pump(const Duration(milliseconds: 700)); // search debounce
    await tester.pumpAndSettle();

    expect(find.widgetWithText(ListTile, 'قلعة دمشق'), findsOneWidget);
    expect(find.widgetWithText(ListTile, 'سوق الحميدية'), findsNothing);
  });

  testWidgets('results stay open after pressing Enter', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    await tester.tap(find.byType(SearchBar));
    await tester.enterText(find.byType(SearchBar), 'قلعة');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(find.widgetWithText(ListTile, 'قلعة دمشق'), findsOneWidget);
  });

  testWidgets('directions show route time for each mode', (tester) async {
    await tester.pumpWidget(_app(location: _FakeLocation()));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(SearchBar));
    await tester.enterText(find.byType(SearchBar), 'قلعة');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'قلعة دمشق'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('الاتجاهات'));
    await tester.pumpAndSettle();

    expect(find.text('موقعك الحالي'), findsOneWidget);
    expect(find.text('قلعة دمشق'), findsWidgets);
    // One tab per way to go, each with its time.
    for (final label in ['سيارة', 'مشي', 'مواصلات', 'تكسي']) {
      expect(find.text(label), findsOneWidget);
    }
    expect(find.text('8 د'), findsWidgets); // car, and taxi (signed out)
    expect(find.text('25 د'), findsOneWidget); // walking
    expect(find.text('33 د'), findsOneWidget); // best public transport

    await tester.tap(find.byTooltip('إنهاء'));
    await tester.pumpAndSettle();
    expect(find.text('25 د'), findsNothing);
  });

  testWidgets('start navigating the chosen way, then end it', (tester) async {
    await tester.pumpWidget(_app(location: _FakeLocation()));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(SearchBar));
    await tester.enterText(find.byType(SearchBar), 'قلعة');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'قلعة دمشق'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('الاتجاهات'));
    await tester.pumpAndSettle();

    // Car: start, the banner replaces the search bar.
    await tester.tap(find.text('بدء'));
    await tester.pumpAndSettle();
    expect(find.byType(SearchBar), findsNothing);
    expect(find.text('كمّل عالمسار'), findsOneWidget);
    expect(find.textContaining('الوصول'), findsOneWidget);
    // Panning stops following until the user asks for it back.
    expect(find.text('رجوع لموقعي'), findsNothing);
    await tester.drag(find.byType(FlutterMap), const Offset(120, 80));
    await tester.pumpAndSettle();
    await tester.tap(find.text('رجوع لموقعي'));
    await tester.pumpAndSettle();
    expect(find.text('رجوع لموقعي'), findsNothing);
    await tester.tap(find.text('إنهاء الملاحة'));
    await tester.pumpAndSettle();
    expect(find.byType(SearchBar), findsOneWidget);
    expect(find.text('مواصلات'), findsOneWidget); // back to the choices

    // Taxi has its own button instead.
    await tester.tap(find.text('تكسي'));
    await tester.pumpAndSettle();
    expect(find.text('بدء'), findsNothing);
    expect(find.text('اطلب تكسي'), findsOneWidget);

    // Public transport goes step by step.
    await tester.tap(find.text('مواصلات'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('بدء'));
    await tester.pumpAndSettle();
    expect(find.textContaining('الخطوة 1 من'), findsOneWidget);
    await tester.tap(find.byTooltip('الخطوة التالية'));
    await tester.pumpAndSettle();
    expect(find.textContaining('الخطوة 2 من'), findsOneWidget);
    expect(find.textContaining('اركب'), findsOneWidget);
  });

  testWidgets('plan a trip between any two places', (tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final routing = _FakeRouting();
    await tester.pumpWidget(_app(location: _FakeLocation(), routing: routing));
    await tester.pumpAndSettle();

    Future<void> pick(String query, String result) async {
      await tester.enterText(find.byType(TextField).last, query);
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ListTile, result));
      await tester.pumpAndSettle();
    }

    // Destination first, from the search bar; the start is "my location".
    await tester.tap(find.byTooltip('الاتجاهات'));
    await tester.pumpAndSettle();
    expect(find.text('اختيار من الخريطة'), findsOneWidget);
    await pick('قلعة', 'قلعة دمشق');
    expect(find.text('موقعك الحالي'), findsOneWidget);
    expect(routing.lastFrom, const LatLng(33.5138, 36.2965));

    // Change the start to another place.
    await tester.tap(find.text('موقعك الحالي'));
    await tester.pumpAndSettle();
    await pick('الاموي', 'الجامع الأموي');
    expect(find.text('الجامع الأموي'), findsWidgets);
    final mosque = routing.lastFrom!;
    final citadel = routing.lastTo!;
    expect(mosque, isNot(const LatLng(33.5138, 36.2965)));

    // Swap: the route now goes the other way.
    await tester.tap(find.byTooltip('تبديل'));
    await tester.pumpAndSettle();
    expect(routing.lastFrom, citadel);
    expect(routing.lastTo, mosque);

    // A pin dropped on the map works as an end too.
    await tester.tap(find.text('قلعة دمشق').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('اختيار من الخريطة'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('تأكيد الموقع'));
    await tester.pumpAndSettle();
    expect(find.text('نقطة على الخريطة'), findsOneWidget);
    expect(find.text('25 د'), findsOneWidget);
  });

  testWidgets('switching to satellite map', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('نوع الخريطة'));
    await tester.pumpAndSettle();
    expect(find.text('عادية'), findsOneWidget);
    expect(find.text('هجينة'), findsOneWidget);

    await tester.tap(find.text('قمر صناعي'));
    await tester.pumpAndSettle();

    // Sheet closed and the button now shows the satellite icon.
    expect(find.text('نوع الخريطة'), findsNothing);
    expect(find.byIcon(Icons.satellite_alt), findsOneWidget);
  });

  testWidgets('place details show info and accept a review', (tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    await tester.tap(find.byType(SearchBar));
    await tester.enterText(find.byType(SearchBar), 'قلعة');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'قلعة دمشق'));
    await tester.pumpAndSettle();

    expect(find.text('قلعة تاريخية'), findsOneWidget);
    expect(find.text('+963 11 000 0000'), findsOneWidget);
    expect(find.text('السبت – الخميس 09:00 – 18:00'), findsOneWidget);
    expect(find.byTooltip('اتصال'), findsOneWidget);
    expect(find.textContaining('لا توجد تقييمات بعد'), findsOneWidget);

    await tester.tap(find.text('أضف تقييمك'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('4 من 5'));
    await tester.enterText(find.byType(TextField).last, 'مكان رائع');
    await tester.tap(find.text('نشر'));
    await tester.pumpAndSettle();

    expect(find.text('مكان رائع'), findsOneWidget);
    expect(find.text('4.0'), findsOneWidget);
    expect(find.text('(1)'), findsOneWidget);
  });

  testWidgets('log in from the search bar and log out', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('تسجيل الدخول'));
    await tester.pumpAndSettle();
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), '0912345678');
    await tester.enterText(fields.at(1), 'wrong');
    await tester.tap(find.text('دخول'));
    await tester.pumpAndSettle();
    expect(find.text('رقم الهاتف أو كلمة المرور غير صحيحة.'), findsOneWidget);

    await tester.enterText(fields.at(1), 'secret123');
    await tester.tap(find.text('دخول'));
    await tester.pumpAndSettle();

    // Back on the map, signed in.
    expect(find.byTooltip('حسابي'), findsOneWidget);
    await tester.tap(find.byTooltip('حسابي'));
    await tester.pumpAndSettle();
    expect(find.text('0912 345 678'), findsOneWidget);
    expect(find.text('وضع السائق'), findsOneWidget);
    expect(find.text('تتبع مركبة'), findsOneWidget);

    await tester.ensureVisible(find.text('تسجيل الخروج'));
    await tester.tap(find.text('تسجيل الخروج'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('تسجيل الدخول'), findsOneWidget);
  });

  testWidgets('order a taxi, follow the driver and rate the trip', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final auth = _auth();
    await auth.login(phone: '+963912345678', password: 'secret123');
    final taxi = FakeTaxiApi();
    await tester.pumpWidget(
      _app(auth: auth, location: _FakeLocation(), taxi: taxi),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byType(SearchBar));
    await tester.enterText(find.byType(SearchBar), 'قلعة');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'قلعة دمشق'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('تكسي'));
    await tester.pumpAndSettle();

    // Quote before ordering.
    expect(find.text('موقعك الحالي'), findsOneWidget);
    expect(find.text('140 ل.س'), findsOneWidget);
    await tester.tap(find.text('اطلب تكسي'));
    // The "searching" spinner never settles; pump past the sheet animation.
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('عم ندوّر على سائق قريب…'), findsOneWidget);
    expect(taxi.riderRide!.dropoff.label, 'قلعة دمشق');

    // A driver accepts.
    final rides = tester.widget<TeryaqApp>(find.byType(TeryaqApp)).rides;
    taxi.setStatus(RideStatus.accepted);
    await rides.refresh();
    await tester.pumpAndSettle();
    expect(find.text('السائق بيوصل خلال 4 د'), findsOneWidget);
    expect(find.text('دمشق 123456'), findsOneWidget);
    expect(find.text('كيا ريو · أصفر'), findsOneWidget);
    expect(find.text('اتصل'), findsOneWidget);
    // The road the car takes to the pickup is drawn, starting at the car.
    final carRoute = find.byWidgetPredicate(
      (w) =>
          w is PolylineLayer &&
          w.polylines.any(
            (l) =>
                l.color == Colors.amber.shade700 &&
                l.points.first == const LatLng(33.515, 36.30),
          ),
    );
    expect(carRoute, findsOneWidget);

    // The driver writes: a badge on the chat button until the rider opens it.
    taxi.receive('أنا بالطريق، سيارة صفرا');
    await rides.refresh();
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: find.byType(Badge), matching: find.text('1')),
      findsOneWidget,
    );
    await tester.tap(find.text('راسل السائق'));
    await tester.pumpAndSettle();
    expect(find.text('أنا بالطريق، سيارة صفرا'), findsOneWidget);
    expect(find.text('أبو سامر'), findsOneWidget);
    await tester.tap(find.widgetWithText(ActionChip, 'عم استناك'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'أنا عند الباب الأزرق');
    await tester.tap(find.byTooltip('إرسال'));
    await tester.pumpAndSettle();
    expect(taxi.sent, ['عم استناك', 'أنا عند الباب الأزرق']);
    expect(find.text('أنا عند الباب الأزرق'), findsOneWidget);
    Navigator.of(tester.element(find.byType(RideChatScreen))).pop();
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: find.byType(Badge), matching: find.text('1')),
      findsNothing,
    );

    taxi.setStatus(RideStatus.inProgress);
    await rides.refresh();
    await tester.pumpAndSettle();
    expect(find.text('بالطريق إلى قلعة دمشق'), findsOneWidget);
    expect(find.text('إلغاء'), findsNothing); // can't cancel mid-trip

    taxi.setStatus(RideStatus.completed);
    await rides.refresh();
    await tester.pumpAndSettle();
    expect(find.text('وصلت بالسلامة! 🎉'), findsOneWidget);
    await tester.tap(find.byTooltip('5 من 5'));
    await tester.pump();
    await tester.tap(find.text('قيّم الرحلة'));
    await tester.pumpAndSettle();

    expect(taxi.lastRating, 5);
    expect(find.text('شكرًا لتقييمك!'), findsOneWidget);
    expect(find.text('وصلت بالسلامة! 🎉'), findsNothing);
  });

  testWidgets('asking for a taxi while signed out opens login', (tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_app(location: _FakeLocation()));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(SearchBar));
    await tester.enterText(find.byType(SearchBar), 'قلعة');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'قلعة دمشق'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('تكسي'));
    await tester.pumpAndSettle();

    expect(find.text('دخول'), findsOneWidget);
  });

  testWidgets('public transport is one of the directions options', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(location: _FakeLocation()));
    await tester.pumpAndSettle();

    // No separate transit button any more.
    expect(find.byTooltip('المواصلات'), findsNothing);

    await tester.tap(find.byType(SearchBar));
    await tester.enterText(find.byType(SearchBar), 'قلعة');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'قلعة دمشق'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('الاتجاهات'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('مواصلات'));
    await tester.pumpAndSettle();

    // Step by step: walk, ride (with the live microbus), walk.
    expect(find.text('امشِ لموقف المزة جبل'), findsOneWidget);
    expect(find.text('اركب سرفيس مزة جبل – كراجات'), findsOneWidget);
    expect(find.textContaining('انزل بـالمرجة'), findsOneWidget);
    expect(find.text('بعد 4 د'), findsOneWidget);
    expect(find.text('امشِ للوجهة'), findsOneWidget);
    expect(find.textContaining('50 ل.س'), findsOneWidget);
    expect(find.byType(VehicleMarker), findsOneWidget);

    // The second option: taxi to the garage, then the timetabled coach.
    await tester.tap(find.byType(ChoiceChip).last);
    await tester.pumpAndSettle();
    expect(find.text('تكسي لـكراج البولمان'), findsOneWidget);
    expect(find.text('انطلاق 23:00'), findsOneWidget);
    expect(find.text('مواعيد ورحلات تانية بين المحافظات'), findsOneWidget);

    // Boarding stop on the map opens its live arrivals.
    await tester.tap(find.byType(ChoiceChip).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(StopMarker).first);
    await tester.pumpAndSettle();
    expect(find.text('عم يوصل'), findsOneWidget);
  });

  testWidgets('taxi tab shows the price and orders', (tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final auth = _auth();
    await auth.login(phone: '+963912345678', password: 'secret123');
    await tester.pumpWidget(_app(auth: auth, location: _FakeLocation()));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('الاتجاهات'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'قلعة');
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'قلعة دمشق'));
    await tester.pumpAndSettle();

    expect(find.text('140 ل.س'), findsOneWidget); // under the taxi tab
    await tester.tap(find.text('تكسي'));
    await tester.pumpAndSettle();
    expect(find.textContaining('السعر المتوقع 140 ل.س'), findsOneWidget);

    await tester.tap(find.text('اطلب تكسي'));
    await tester.pumpAndSettle();
    expect(find.text('ترياق تكسي'), findsOneWidget);
  });
}

TeryaqApp _app({
  AuthController? auth,
  LocationService location = const LocationService(),
  TaxiApi? taxi,
  RoutingService? routing,
}) {
  final a = auth ?? _auth();
  return TeryaqApp(
    placesRepository: InMemoryPlacesRepository(),
    routingService: routing ?? _FakeRouting(),
    detailsService: _FakeDetails(),
    reviewsRepository: _MemoryReviews(),
    auth: a,
    rides: RideController(
      api: taxi ?? FakeTaxiApi(),
      auth: a,
      pollInterval: null,
    ),
    transitApi: FakeTransitApi(),
    transitRefresh: null,
    locationService: location,
    showTiles: false,
  );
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
      duration: Duration(minutes: mode == TravelMode.driving ? 8 : 25),
    );
  }
}

class _FakeLocation implements LocationService {
  @override
  Future<void> ensureAccess() async {}

  @override
  Future<Position> current() async => Position(
    latitude: 33.5138,
    longitude: 36.2965,
    timestamp: DateTime(2026),
    accuracy: 5,
    altitude: 0,
    altitudeAccuracy: 0,
    heading: 0,
    headingAccuracy: 0,
    speed: -1,
    speedAccuracy: 0,
  );

  @override
  Stream<Position> positions() => const Stream.empty();
}

class _FakeDetails implements PlaceDetailsService {
  @override
  Future<PlaceExtras> details(Place place) async => const PlaceExtras(
    description: 'قلعة تاريخية',
    phone: '+963 11 000 0000',
    openingHours: 'Sa-Th 09:00-18:00',
  );
}

class _MemoryReviews implements ReviewsRepository {
  final _reviews = <String, List<Review>>{};

  @override
  Future<List<Review>> reviewsFor(String placeId) async => [
    ...?_reviews[placeId],
  ];

  @override
  Future<void> add(String placeId, Review review) async =>
      (_reviews[placeId] ??= []).insert(0, review);
}

AuthController _auth([FakeAuthApi? api]) =>
    AuthController(api: api ?? FakeAuthApi(), store: _MemoryTokenStore());

class _MemoryTokenStore implements TokenStore {
  String? token;

  @override
  Future<String?> read() async => token;

  @override
  Future<void> write(String? value) async => token = value;
}

/// Accepts one account: 0912345678 / secret123.
class FakeAuthApi implements AuthApi {
  static const _user = AppUser(id: 1, name: 'قاسم', phone: '+963912345678');

  @override
  Future<AuthSession> login({
    required String phone,
    required String password,
  }) async {
    if (phone == _user.phone && password == 'secret123') {
      return const AuthSession(user: _user, token: 't1');
    }
    throw const AuthException(
      'رقم الهاتف أو كلمة المرور غير صحيحة.',
      fieldErrors: {'phone': 'رقم الهاتف أو كلمة المرور غير صحيحة.'},
    );
  }

  @override
  Future<AuthSession> register({
    required String name,
    required String phone,
    required String password,
  }) async => AuthSession(
    user: AppUser(id: 2, name: name, phone: phone),
    token: 't2',
  );

  @override
  Future<AppUser> me(String token) async => _user;

  @override
  Future<void> logout(String token) async {}
}
