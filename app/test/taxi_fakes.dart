import 'package:latlong2/latlong.dart';
import 'package:teryaq_app/core/api_client.dart';
import 'package:teryaq_app/features/taxi/data/taxi_api.dart';
import 'package:teryaq_app/features/taxi/models/ride.dart';

const fakeDriver = DriverInfo(
  name: 'أبو سامر',
  phone: '+963933000111',
  vehicle: Vehicle(
    make: 'كيا',
    model: 'ريو',
    color: 'أصفر',
    plate: 'دمشق 123456',
  ),
  rating: RatingSummary(average: 4.8, count: 12),
  location: LatLng(33.515, 36.30),
);

/// In-memory Teryaq Taxi server. Tests move rides along with [setStatus].
class FakeTaxiApi implements TaxiApi {
  /// What the last order asked to pay with.
  String? lastPaymentMethod;

  Ride? riderRide;
  int? lastRating;

  DriverProfile? profile;
  List<Ride> nearby = [];
  Ride? driverRide;
  bool? online;

  static const _vehicle = Vehicle(
    make: 'كيا',
    model: 'ريو',
    color: 'أصفر',
    plate: 'دمشق 123456',
  );

  void setStatus(RideStatus status) {
    final r = riderRide!;
    riderRide = Ride(
      id: r.id,
      status: status,
      pickup: r.pickup,
      dropoff: r.dropoff,
      distanceMeters: r.distanceMeters,
      duration: r.duration,
      fare: r.fare,
      driver: status == RideStatus.requested ? null : fakeDriver,
      driverEta: status == RideStatus.accepted
          ? const Duration(minutes: 4)
          : null,
    );
  }

  @override
  Future<TripQuote> quote(LatLng from, LatLng to) async => const TripQuote(
    distanceMeters: 3000,
    duration: Duration(minutes: 10),
    fare: 140,
    currency: 'ل.س',
  );

  @override
  Future<Ride> requestRide(RidePoint pickup, RidePoint dropoff, {String paymentMethod = 'cash'}) async {
    lastPaymentMethod = paymentMethod;
    if (riderRide?.status.isActive ?? false) {
      throw const ApiException('عندك طلب تكسي جاري.');
    }
    return riderRide = Ride(
      id: 7,
      status: RideStatus.requested,
      pickup: pickup,
      dropoff: dropoff,
      distanceMeters: 3000,
      duration: const Duration(minutes: 10),
      fare: 140,
    );
  }

  @override
  Future<Ride?> currentRide() async => riderRide;

  @override
  Future<Ride> ride(int id) async => riderRide!;

  @override
  Future<Ride> cancelRide(int id) async {
    setStatus(RideStatus.cancelled);
    final r = riderRide!;
    riderRide = null;
    return r;
  }

  @override
  Future<Ride> rateRide(int id, int rating, {String? comment}) async {
    lastRating = rating;
    final r = riderRide!;
    riderRide = null;
    return r;
  }

  @override
  Future<DriverProfile?> driverProfile() async => profile;

  @override
  Future<DriverProfile> applyAsDriver({
    required String make,
    required String model,
    required String color,
    required String plate,
    String? company,
  }) async {
    if (plate == 'دمشق 777') {
      throw const ApiException(
        'هاللوحة مسجّلة لسائق تاني.',
        fieldErrors: {'plate_number': 'هاللوحة مسجّلة لسائق تاني.'},
      );
    }
    return profile = DriverProfile(
      status: DriverStatus.pending,
      vehicle: Vehicle(make: make, model: model, color: color, plate: plate),
    );
  }

  @override
  Future<DriverProfile> setOnline(bool online, {LatLng? at}) async {
    this.online = online;
    return profile = DriverProfile(
      status: DriverStatus.approved,
      vehicle: _vehicle,
      isOnline: online,
    );
  }

  @override
  Future<void> updateLocation(LatLng at) async {}

  @override
  Future<List<Ride>> availableRides() async => nearby;

  @override
  Future<Ride?> driverCurrentRide() async => driverRide;

  @override
  Future<Ride> acceptRide(int id) async {
    final r = nearby.firstWhere((r) => r.id == id);
    nearby = [];
    return driverRide = _driverView(r, RideStatus.accepted);
  }

  @override
  Future<Ride?> driverAction(int id, DriverAction action) async {
    final r = driverRide!;
    driverRide = switch (action) {
      DriverAction.arrived => _driverView(r, RideStatus.arrived),
      DriverAction.start => _driverView(r, RideStatus.inProgress),
      DriverAction.complete => null,
      DriverAction.release => null,
    };
    return action == DriverAction.complete
        ? _driverView(r, RideStatus.completed)
        : driverRide;
  }

  static Ride _driverView(Ride r, RideStatus status) => Ride(
    id: r.id,
    status: status,
    pickup: r.pickup,
    dropoff: r.dropoff,
    distanceMeters: r.distanceMeters,
    duration: r.duration,
    fare: r.fare,
    rider: const RiderInfo(name: 'سلمى', phone: '+963944555666'),
  );
}

Ride nearbyRequest({int id = 21}) => Ride(
  id: id,
  status: RideStatus.requested,
  pickup: const RidePoint(LatLng(33.5114, 36.3066), 'الجامع الأموي'),
  dropoff: const RidePoint(LatLng(33.5115, 36.3020), 'قلعة دمشق'),
  distanceMeters: 3000,
  duration: const Duration(minutes: 10),
  fare: 140,
  distanceToPickupMeters: 850,
);
