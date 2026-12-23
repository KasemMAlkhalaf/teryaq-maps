import 'package:latlong2/latlong.dart';

const _distance = Distance();

/// The part of [route] still ahead of a car at [at]: starts at the car and
/// joins the route after its nearest point, so the line shrinks as it drives.
List<LatLng> remainingRoute(List<LatLng> route, LatLng at) {
  if (route.isEmpty) return [at];
  var nearest = 0;
  var best = double.infinity;
  for (var i = 0; i < route.length; i++) {
    final d = _distance(at, route[i]);
    if (d < best) {
      best = d;
      nearest = i;
    }
  }
  return [at, ...route.sublist(nearest + 1)];
}

/// How far [at] is from the closest point of [route], in meters.
double distanceFromRoute(List<LatLng> route, LatLng at) {
  var best = double.infinity;
  for (final p in route) {
    final d = _distance(at, p);
    if (d < best) best = d;
  }
  return best;
}
