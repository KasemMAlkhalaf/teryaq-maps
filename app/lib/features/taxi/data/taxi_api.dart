import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../../../core/api_client.dart';
import '../models/ride.dart';

enum DriverAction { arrived, start, complete, release }

/// Teryaq Taxi on the server, for both riders and drivers.
abstract class TaxiApi {
  // Rider
  Future<TripQuote> quote(LatLng from, LatLng to);
  Future<Ride> requestRide(
    RidePoint pickup,
    RidePoint dropoff, {
    String paymentMethod = 'cash',
  });
  Future<Ride?> currentRide();
  Future<Ride> ride(int id);
  Future<Ride> cancelRide(int id);
  Future<Ride> rateRide(int id, int rating, {String? comment});

  // Chat (rider and driver of the same ride)
  Future<ChatThread> messages(int rideId, {int? after});
  Future<RideMessage> sendMessage(int rideId, String body);

  // Driver
  Future<DriverProfile?> driverProfile();
  Future<DriverProfile> applyAsDriver({
    required String make,
    required String model,
    required String color,
    required String plate,
    String? company,
  });
  Future<DriverProfile> setOnline(bool online, {LatLng? at});
  Future<void> updateLocation(LatLng at);
  Future<List<Ride>> availableRides();
  Future<Ride?> driverCurrentRide();
  Future<Ride> acceptRide(int id);

  /// Returns the updated ride, or null after [DriverAction.release].
  Future<Ride?> driverAction(int id, DriverAction action);
}

class HttpTaxiApi implements TaxiApi {
  HttpTaxiApi({
    required this.token,
    http.Client? client,
    String baseUrl = apiBaseUrl,
  }) : _api = ApiClient(client: client, baseUrl: baseUrl);

  /// The signed-in user's token, read on every call.
  final String? Function() token;
  final ApiClient _api;

  Future<Map<String, dynamic>> _send(
    String method,
    String path, [
    Map<String, Object?>? data,
  ]) {
    final t = token();
    if (t == null) throw const Unauthenticated();
    return _api.send(method, path, data: data, token: t);
  }

  static Map<String, Object?> _point(LatLng p) => {
    'lat': p.latitude,
    'lng': p.longitude,
  };

  static Ride? _ride(Map<String, dynamic> body) => body['ride'] == null
      ? null
      : Ride.fromJson(body['ride'] as Map<String, dynamic>);

  @override
  Future<TripQuote> quote(LatLng from, LatLng to) async {
    final body = await _send('POST', 'taxi/quote', {
      'pickup': _point(from),
      'dropoff': _point(to),
    });
    return TripQuote.fromJson(body['quote'] as Map<String, dynamic>);
  }

  @override
  Future<Ride> requestRide(
    RidePoint pickup,
    RidePoint dropoff, {
    String paymentMethod = 'cash',
  }) async => _ride(
    await _send('POST', 'taxi/rides', {
      'pickup': pickup.toJson(),
      'dropoff': dropoff.toJson(),
      'payment_method': paymentMethod,
    }),
  )!;

  @override
  Future<Ride?> currentRide() async =>
      _ride(await _send('GET', 'taxi/rides/current'));

  @override
  Future<Ride> ride(int id) async =>
      _ride(await _send('GET', 'taxi/rides/$id'))!;

  @override
  Future<Ride> cancelRide(int id) async =>
      _ride(await _send('POST', 'taxi/rides/$id/cancel'))!;

  @override
  Future<Ride> rateRide(int id, int rating, {String? comment}) async => _ride(
    await _send('POST', 'taxi/rides/$id/rate', {
      'rating': rating,
      if (comment != null && comment.trim().isNotEmpty)
        'comment': comment.trim(),
    }),
  )!;

  @override
  Future<ChatThread> messages(int rideId, {int? after}) async =>
      ChatThread.fromJson(
        await _send(
          'GET',
          after == null
              ? 'taxi/rides/$rideId/messages'
              : 'taxi/rides/$rideId/messages?after=$after',
        ),
      );

  @override
  Future<RideMessage> sendMessage(int rideId, String body) async =>
      RideMessage.fromJson(
        (await _send('POST', 'taxi/rides/$rideId/messages', {
              'body': body,
            }))['message']
            as Map<String, dynamic>,
      );

  @override
  Future<DriverProfile?> driverProfile() async {
    final body = await _send('GET', 'driver');
    final json = body['driver'] as Map<String, dynamic>?;
    return json == null ? null : DriverProfile.fromJson(json);
  }

  @override
  Future<DriverProfile> applyAsDriver({
    required String make,
    required String model,
    required String color,
    required String plate,
    String? company,
  }) async {
    final body = await _send('POST', 'driver', {
      'vehicle_make': make,
      'vehicle_model': model,
      'vehicle_color': color,
      'plate_number': plate,
      if (company != null && company.isNotEmpty) 'company': company,
    });
    return DriverProfile.fromJson(body['driver'] as Map<String, dynamic>);
  }

  @override
  Future<DriverProfile> setOnline(bool online, {LatLng? at}) async {
    final body = await _send('POST', 'driver/availability', {
      'online': online,
      if (at != null) ..._point(at),
    });
    return DriverProfile.fromJson(body['driver'] as Map<String, dynamic>);
  }

  @override
  Future<void> updateLocation(LatLng at) async {
    await _send('POST', 'driver/location', _point(at));
  }

  @override
  Future<List<Ride>> availableRides() async {
    final body = await _send('GET', 'driver/rides/available');
    return [
      for (final r in body['rides'] as List)
        Ride.fromJson(r as Map<String, dynamic>),
    ];
  }

  @override
  Future<Ride?> driverCurrentRide() async =>
      _ride(await _send('GET', 'driver/rides/current'));

  @override
  Future<Ride> acceptRide(int id) async =>
      _ride(await _send('POST', 'driver/rides/$id/accept'))!;

  @override
  Future<Ride?> driverAction(int id, DriverAction action) async =>
      _ride(await _send('POST', 'driver/rides/$id/${action.name}'));
}
