import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import 'route.dart';

const _distance = Distance();

/// Where a position is along a path: snapped onto its nearest segment.
class PathProgress {
  const PathProgress({
    required this.along,
    required this.total,
    required this.offset,
  });

  /// Measures [at] against [path]. A local flat projection is plenty at
  /// city scale.
  factory PathProgress.of(List<LatLng> path, LatLng at) {
    if (path.length < 2) {
      final d = path.isEmpty ? 0.0 : _distance(path.first, at);
      return PathProgress(along: 0, total: 0, offset: d);
    }
    final cosLat = math.cos(at.latitude * math.pi / 180);
    const m = 111320.0; // metres per degree of latitude
    double x(LatLng p) => (p.longitude - at.longitude) * m * cosLat;
    double y(LatLng p) => (p.latitude - at.latitude) * m;

    var total = 0.0;
    var bestOffset = double.infinity;
    var bestAlong = 0.0;
    for (var i = 0; i < path.length - 1; i++) {
      final ax = x(path[i]), ay = y(path[i]);
      final bx = x(path[i + 1]), by = y(path[i + 1]);
      final dx = bx - ax, dy = by - ay;
      final len2 = dx * dx + dy * dy;
      final len = math.sqrt(len2);
      // The user is at the origin; t is how far along the segment the
      // nearest point is.
      final t = len2 == 0 ? 0.0 : ((-ax * dx - ay * dy) / len2).clamp(0.0, 1.0);
      final px = ax + t * dx, py = ay + t * dy;
      final offset = math.sqrt(px * px + py * py);
      if (offset < bestOffset) {
        bestOffset = offset;
        bestAlong = total + t * len;
      }
      total += len;
    }
    return PathProgress(along: bestAlong, total: total, offset: bestOffset);
  }

  /// Metres from the path's start to the snapped point.
  final double along;
  final double total;

  /// Metres between the position and the path.
  final double offset;

  double get remaining => math.max(0, total - along);
}

/// Live progress of a car or walking route.
class RouteProgress {
  RouteProgress._(this.route, this.at, this.position, this.next, this.toNext);

  factory RouteProgress.of(RouteResult route, LatLng at) {
    final position = PathProgress.of(route.points, at);
    RouteStep? next;
    var toNext = position.remaining;
    for (final step in route.steps) {
      if (step.type == 'depart') continue;
      final along = PathProgress.of(route.points, step.location).along;
      // A few metres of slack so a maneuver just passed doesn't linger.
      if (along > position.along + 8) {
        next = step;
        toNext = along - position.along;
        break;
      }
    }
    return RouteProgress._(route, at, position, next, toNext);
  }

  final RouteResult route;

  /// The raw position.
  final LatLng at;
  final PathProgress position;

  /// The coming maneuver, if the route has steps.
  final RouteStep? next;

  /// Metres to [next] (or to the end).
  final double toNext;

  double get remainingMeters => position.remaining;

  /// Remaining time, scaled from the route's own estimate.
  Duration get remainingTime {
    final total = position.total;
    if (total <= 0) return Duration.zero;
    return route.duration * (position.remaining / total);
  }

  /// Off the road the route takes.
  bool get offRoute => position.offset > 60;

  bool get arrived =>
      position.remaining < 25 ||
      (route.points.isNotEmpty && _distance(route.points.last, at) < 30);
}
