import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../../../core/api_client.dart';
import '../models/transit.dart';

/// Teryaq Transport. Public: no account needed.
abstract class TransitApi {
  Future<List<TransitStop>> nearbyStops(LatLng at, {int radius = 1500});
  Future<StopDetail> stop(int id);
  Future<List<LineListItem>> lines();
  Future<LineDetail> line(int id);
  Future<List<String>> cities();

  /// Public-transport ways from [from] to [to], best first (may be empty).
  Future<List<TransitOption>> plan(LatLng from, LatLng to);
  Future<List<IntercityTrip>> trips({
    required String from,
    required String to,
    required DateTime date,
  });

  /// The vehicle a tracker code belongs to (throws [ApiException] if wrong).
  Future<TrackedVehicle> tracker(String code);
  Future<void> sendTrackerLocation(String code, LatLng at, {double? speedKmh});
}

class HttpTransitApi implements TransitApi {
  HttpTransitApi({http.Client? client, String baseUrl = apiBaseUrl})
    : _api = ApiClient(client: client, baseUrl: baseUrl);

  final ApiClient _api;

  Future<Map<String, dynamic>> _get(String path, [Map<String, String>? q]) =>
      _api.send(
        'GET',
        q == null ? path : '$path?${Uri(queryParameters: q).query}',
      );

  @override
  Future<List<TransitStop>> nearbyStops(LatLng at, {int radius = 1500}) async {
    final body = await _get('transit/stops/nearby', {
      'lat': at.latitude.toStringAsFixed(6),
      'lng': at.longitude.toStringAsFixed(6),
      'radius': '$radius',
    });
    return [
      for (final s in body['stops'] as List)
        TransitStop.fromJson(s as Map<String, dynamic>),
    ];
  }

  @override
  Future<StopDetail> stop(int id) async =>
      StopDetail.fromJson(await _get('transit/stops/$id'));

  @override
  Future<List<LineListItem>> lines() async {
    final body = await _get('transit/lines');
    return [
      for (final l in body['lines'] as List)
        LineListItem.fromJson(l as Map<String, dynamic>),
    ];
  }

  @override
  Future<LineDetail> line(int id) async => LineDetail.fromJson(
    (await _get('transit/lines/$id'))['line'] as Map<String, dynamic>,
  );

  @override
  Future<List<TransitOption>> plan(LatLng from, LatLng to) async {
    final body = await _get('transit/plan', {
      'from_lat': from.latitude.toStringAsFixed(6),
      'from_lng': from.longitude.toStringAsFixed(6),
      'to_lat': to.latitude.toStringAsFixed(6),
      'to_lng': to.longitude.toStringAsFixed(6),
    });
    return [
      for (final o in body['options'] as List)
        TransitOption.fromJson(o as Map<String, dynamic>),
    ];
  }

  @override
  Future<List<String>> cities() async => [
    for (final c in (await _get('transit/cities'))['cities'] as List) '$c',
  ];

  @override
  Future<List<IntercityTrip>> trips({
    required String from,
    required String to,
    required DateTime date,
  }) async {
    final day =
        '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
    final body = await _get('transit/trips', {
      'from': from,
      'to': to,
      'date': day,
    });
    return [
      for (final t in body['trips'] as List)
        IntercityTrip.fromJson(t as Map<String, dynamic>),
    ];
  }

  @override
  Future<TrackedVehicle> tracker(String code) async {
    final body = await _api.send(
      'GET',
      'transit/tracker',
      headers: {'X-Vehicle-Code': code},
    );
    return TrackedVehicle.fromJson(body['vehicle'] as Map<String, dynamic>);
  }

  @override
  Future<void> sendTrackerLocation(
    String code,
    LatLng at, {
    double? speedKmh,
  }) async {
    await _api.send(
      'POST',
      'transit/tracker/location',
      headers: {'X-Vehicle-Code': code},
      data: {
        'lat': at.latitude,
        'lng': at.longitude,
        if (speedKmh != null && speedKmh >= 0) 'speed_kmh': speedKmh,
      },
    );
  }
}
