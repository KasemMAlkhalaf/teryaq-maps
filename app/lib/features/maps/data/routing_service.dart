import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../models/route.dart';

class RouteUnavailable implements Exception {
  const RouteUnavailable(this.message);

  final String message;

  @override
  String toString() => message;
}

abstract class RoutingService {
  Future<RouteResult> route(LatLng from, LatLng to, TravelMode mode);
}

/// Routes via OSRM. The default servers are the free FOSSGIS instances
/// (one per profile), suitable for development only; point [baseUrl] at a
/// Teryaq-hosted OSRM before public release.
/// Policy: https://routing.openstreetmap.de/about.html
class OsrmRoutingService implements RoutingService {
  OsrmRoutingService({
    http.Client? client,
    this.baseUrl = 'https://routing.openstreetmap.de',
  }) : _client = client ?? http.Client();

  final http.Client _client;
  final String baseUrl;

  static const _paths = {
    TravelMode.driving: 'routed-car/route/v1/driving',
    TravelMode.walking: 'routed-foot/route/v1/foot',
  };

  @override
  Future<RouteResult> route(LatLng from, LatLng to, TravelMode mode) async {
    // OSRM takes lon,lat pairs.
    final coords =
        '${from.longitude},${from.latitude};${to.longitude},${to.latitude}';
    final uri = Uri.parse('$baseUrl/${_paths[mode]}/$coords').replace(
      queryParameters: {
        'overview': 'full',
        'geometries': 'geojson',
        'steps': 'true',
      },
    );

    final http.Response response;
    try {
      response = await _client.get(uri).timeout(const Duration(seconds: 15));
    } catch (_) {
      throw const RouteUnavailable('تعذّر الاتصال بخدمة المسارات.');
    }
    // JSON is UTF-8; street names would garble if a server left out the charset.
    final body =
        jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    final routes = body['routes'] as List?;
    if (body['code'] != 'Ok' || routes == null || routes.isEmpty) {
      throw const RouteUnavailable('لا يوجد مسار إلى هذا المكان.');
    }

    final route = routes.first as Map<String, dynamic>;
    final coordinates =
        (route['geometry'] as Map<String, dynamic>)['coordinates'] as List;
    return RouteResult(
      mode: mode,
      points: [
        for (final c in coordinates.cast<List>())
          LatLng((c[1] as num).toDouble(), (c[0] as num).toDouble()),
      ],
      distanceMeters: (route['distance'] as num).toDouble(),
      duration: Duration(seconds: (route['duration'] as num).round()),
      steps: [
        for (final leg in (route['legs'] as List? ?? const []).cast<Map>())
          for (final step in (leg['steps'] as List? ?? const []).cast<Map>())
            _step(step['maneuver'] as Map, step['name'] as String? ?? ''),
      ],
    );
  }

  static RouteStep _step(Map maneuver, String name) {
    final at = maneuver['location'] as List;
    return RouteStep(
      type: maneuver['type'] as String,
      modifier: maneuver['modifier'] as String?,
      exit: maneuver['exit'] as int?,
      name: name,
      location: LatLng((at[1] as num).toDouble(), (at[0] as num).toDouble()),
    );
  }
}
