import 'package:latlong2/latlong.dart';

enum RideStatus {
  requested('عم ندوّر على سائق'),
  accepted('السائق جايي لعندك'),
  arrived('السائق وصل'),
  inProgress('بالطريق'),
  completed('وصلت'),
  cancelled('انلغت');

  const RideStatus(this.label);

  final String label;

  static RideStatus fromJson(String value) => switch (value) {
    'requested' => requested,
    'accepted' => accepted,
    'arrived' => arrived,
    'in_progress' => inProgress,
    'completed' => completed,
    _ => cancelled,
  };

  /// A ride is going on: the rider can't order another one.
  bool get isActive => index <= inProgress.index;
}

/// A named spot: where to pick up or drop off.
class RidePoint {
  const RidePoint(this.location, this.label);

  factory RidePoint.fromJson(Map<String, dynamic> json) => RidePoint(
    LatLng((json['lat'] as num).toDouble(), (json['lng'] as num).toDouble()),
    json['label'] as String? ?? '',
  );

  final LatLng location;
  final String label;

  Map<String, Object?> toJson() => {
    'lat': location.latitude,
    'lng': location.longitude,
    'label': label,
  };
}

class TripQuote {
  const TripQuote({
    required this.distanceMeters,
    required this.duration,
    required this.fare,
    required this.currency,
    this.paymentMethods = const ['cash'],
  });

  factory TripQuote.fromJson(Map<String, dynamic> json) => TripQuote(
    distanceMeters: (json['distance_m'] as num).toDouble(),
    duration: Duration(seconds: json['duration_s'] as int),
    fare: json['fare'] as int,
    currency: json['currency'] as String? ?? 'ل.س',
    paymentMethods: [
      for (final m in json['payment_methods'] as List? ?? const ['cash']) '$m',
    ],
  );

  final double distanceMeters;
  final Duration duration;
  final int fare;
  final String currency;

  /// 'cash', and 'teryaq_pay' when Teryaq Bank is connected.
  final List<String> paymentMethods;
}

/// How a ride is paid: cash to the driver, or from the Teryaq Bank wallet.
class RidePayment {
  const RidePayment({
    this.method = 'cash',
    this.status = 'cash',
    this.label = 'نقداً للسائق',
    this.link,
  });

  factory RidePayment.fromJson(Map<String, dynamic>? json) => json == null
      ? const RidePayment()
      : RidePayment(
          method: json['method'] as String? ?? 'cash',
          status: json['status'] as String? ?? 'cash',
          label: json['label'] as String? ?? '',
          link: json['link'] as String?,
        );

  final String method;

  /// cash | pending | paid | failed
  final String status;
  final String label;

  /// teryaqpay://pay/… while a wallet payment is waiting; opens Teryaq Bank.
  final String? link;

  bool get byWallet => method == 'teryaq_pay';
}

class Vehicle {
  const Vehicle({
    required this.make,
    required this.model,
    required this.color,
    required this.plate,
  });

  final String make;
  final String model;
  final String color;
  final String plate;

  String get description => '$make $model · $color';
}

class RatingSummary {
  const RatingSummary({this.average, this.count = 0});

  factory RatingSummary.fromJson(Map<String, dynamic>? json) => RatingSummary(
    average: (json?['average'] as num?)?.toDouble(),
    count: json?['count'] as int? ?? 0,
  );

  final double? average;
  final int count;
}

class DriverInfo {
  const DriverInfo({
    required this.name,
    required this.phone,
    required this.vehicle,
    this.company,
    this.rating = const RatingSummary(),
    this.location,
  });

  factory DriverInfo.fromJson(Map<String, dynamic> json) {
    final v = json['vehicle'] as Map<String, dynamic>;
    final loc = json['location'] as Map<String, dynamic>?;
    return DriverInfo(
      name: json['name'] as String,
      phone: json['phone'] as String,
      company: json['company'] as String?,
      vehicle: Vehicle(
        make: v['make'] as String,
        model: v['model'] as String,
        color: v['color'] as String,
        plate: v['plate'] as String,
      ),
      rating: RatingSummary.fromJson(json['rating'] as Map<String, dynamic>?),
      location: loc == null
          ? null
          : LatLng(
              (loc['lat'] as num).toDouble(),
              (loc['lng'] as num).toDouble(),
            ),
    );
  }

  final String name;
  final String phone;
  final String? company;
  final Vehicle vehicle;
  final RatingSummary rating;

  /// Live position while the driver is on the way or driving.
  final LatLng? location;
}

class RiderInfo {
  const RiderInfo({required this.name, required this.phone});

  final String name;
  final String phone;
}

class Ride {
  const Ride({
    required this.id,
    required this.status,
    required this.pickup,
    required this.dropoff,
    required this.distanceMeters,
    required this.duration,
    required this.fare,
    this.currency = 'ل.س',
    this.rating,
    this.cancelledBy,
    this.driver,
    this.driverEta,
    this.rider,
    this.distanceToPickupMeters,
    this.payment = const RidePayment(),
    this.unreadMessages = 0,
  });

  factory Ride.fromJson(Map<String, dynamic> json) {
    final rider = json['rider'] as Map<String, dynamic>?;
    return Ride(
      id: json['id'] as int,
      status: RideStatus.fromJson(json['status'] as String),
      pickup: RidePoint.fromJson(json['pickup'] as Map<String, dynamic>),
      dropoff: RidePoint.fromJson(json['dropoff'] as Map<String, dynamic>),
      distanceMeters: (json['distance_m'] as num).toDouble(),
      duration: Duration(seconds: json['duration_s'] as int),
      fare: json['fare'] as int,
      currency: json['currency'] as String? ?? 'ل.س',
      rating: json['rating'] as int?,
      cancelledBy: json['cancelled_by'] as String?,
      driver: json['driver'] == null
          ? null
          : DriverInfo.fromJson(json['driver'] as Map<String, dynamic>),
      driverEta: json['driver_eta_s'] == null
          ? null
          : Duration(seconds: json['driver_eta_s'] as int),
      rider: rider == null
          ? null
          : RiderInfo(
              name: rider['name'] as String,
              phone: rider['phone'] as String,
            ),
      distanceToPickupMeters: (json['distance_to_pickup_m'] as num?)
          ?.toDouble(),
      payment: RidePayment.fromJson(json['payment'] as Map<String, dynamic>?),
      unreadMessages: json['unread_messages'] as int? ?? 0,
    );
  }

  /// Chat messages from the other side not opened yet (the badge).
  final int unreadMessages;

  /// Rider and driver can chat from the moment a driver accepts until the end.
  bool get chatOpen =>
      status == RideStatus.accepted ||
      status == RideStatus.arrived ||
      status == RideStatus.inProgress;

  final RidePayment payment;

  final int id;
  final RideStatus status;
  final RidePoint pickup;
  final RidePoint dropoff;
  final double distanceMeters;
  final Duration duration;
  final int fare;
  final String currency;
  final int? rating;

  /// `rider` or `timeout` when cancelled.
  final String? cancelledBy;

  /// Seen by the rider once a driver accepts.
  final DriverInfo? driver;
  final Duration? driverEta;

  /// Seen by the driver once they accept.
  final RiderInfo? rider;
  final double? distanceToPickupMeters;
}

/// One message in a ride's chat between the rider and the driver.
class RideMessage {
  const RideMessage({
    required this.id,
    required this.fromDriver,
    required this.mine,
    required this.body,
    required this.sentAt,
    this.read = false,
  });

  factory RideMessage.fromJson(Map<String, dynamic> json) => RideMessage(
    id: json['id'] as int,
    fromDriver: json['from'] == 'driver',
    mine: json['mine'] as bool,
    body: json['body'] as String,
    sentAt: DateTime.parse(json['sent_at'] as String),
    read: json['read'] as bool? ?? false,
  );

  final int id;
  final bool fromDriver;
  final bool mine;
  final String body;
  final DateTime sentAt;

  /// The other side opened it (shown as a tick on my own messages).
  final bool read;
}

/// What the chat screen loads: messages, whether writing is still allowed,
/// and the quick replies offered by the server.
class ChatThread {
  const ChatThread({
    required this.messages,
    required this.open,
    this.quickReplies = const [],
  });

  factory ChatThread.fromJson(Map<String, dynamic> json) => ChatThread(
    messages: [
      for (final m in json['messages'] as List)
        RideMessage.fromJson(m as Map<String, dynamic>),
    ],
    open: json['open'] as bool,
    quickReplies: [
      for (final q in json['quick_replies'] as List? ?? const []) q as String,
    ],
  );

  final List<RideMessage> messages;
  final bool open;
  final List<String> quickReplies;
}

enum DriverStatus { pending, approved, suspended }

class DriverProfile {
  const DriverProfile({
    required this.status,
    required this.vehicle,
    this.company,
    this.isOnline = false,
    this.rating = const RatingSummary(),
  });

  factory DriverProfile.fromJson(Map<String, dynamic> json) => DriverProfile(
    status: DriverStatus.values.firstWhere(
      (s) => s.name == json['status'],
      orElse: () => DriverStatus.pending,
    ),
    company: json['company'] as String?,
    vehicle: Vehicle(
      make: json['vehicle_make'] as String,
      model: json['vehicle_model'] as String,
      color: json['vehicle_color'] as String,
      plate: json['plate_number'] as String,
    ),
    isOnline: json['is_online'] as bool? ?? false,
    rating: RatingSummary.fromJson(json['rating'] as Map<String, dynamic>?),
  );

  final DriverStatus status;
  final String? company;
  final Vehicle vehicle;
  final bool isOnline;
  final RatingSummary rating;
}

/// "1,250 ل.س"
String formatFare(int amount, [String currency = 'ل.س']) {
  final digits = amount.toString();
  final grouped = digits.replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => ',',
  );
  return '$grouped $currency';
}
