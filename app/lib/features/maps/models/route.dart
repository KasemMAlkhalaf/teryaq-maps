import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import 'place.dart';

enum TravelMode {
  driving('سيارة', Icons.directions_car),
  walking('مشي', Icons.directions_walk);

  const TravelMode(this.label, this.icon);

  final String label;
  final IconData icon;
}

/// What the directions panel offers.
enum TripMode {
  driving('سيارة', Icons.directions_car),
  walking('مشي', Icons.directions_walk),
  transit('مواصلات', Icons.directions_bus),
  taxi('تكسي', Icons.local_taxi);

  const TripMode(this.label, this.icon);

  final String label;
  final IconData icon;

  /// The road route drawn for this option (transit draws its own legs).
  TravelMode? get road => switch (this) {
    driving || taxi => TravelMode.driving,
    walking => TravelMode.walking,
    transit => null,
  };
}

class RouteResult {
  const RouteResult({
    required this.mode,
    required this.points,
    required this.distanceMeters,
    required this.duration,
    this.steps = const [],
  });

  final TravelMode mode;

  /// The route's path, from origin to destination.
  final List<LatLng> points;
  final double distanceMeters;
  final Duration duration;

  /// Turn-by-turn steps, in order; empty when the service gave none.
  final List<RouteStep> steps;
}

/// One maneuver of a route (OSRM's `step.maneuver`), told in Arabic.
class RouteStep {
  const RouteStep({
    required this.type,
    required this.location,
    this.modifier,
    this.exit,
    this.name = '',
  });

  /// OSRM maneuver type: depart, turn, roundabout, arrive, …
  final String type;
  final String? modifier;

  /// Roundabout exit number.
  final int? exit;

  /// The street taken after the maneuver.
  final String name;
  final LatLng location;

  bool get isArrival => type == 'arrive';

  String get instruction {
    final onto = name.isEmpty ? '' : ' على $name';
    switch (type) {
      case 'depart':
        return name.isEmpty ? 'انطلق' : 'انطلق على $name';
      case 'arrive':
        return 'وصلت لوجهتك';
      case 'roundabout' || 'rotary':
        return exit == null
            ? 'فوت عالدوّار$onto'
            : 'بالدوّار خود المخرج ${_ordinal(exit!)}$onto';
      case 'exit roundabout' || 'exit rotary':
        return 'اطلع من الدوّار$onto';
      case 'end of road':
        return 'بآخر الطريق ${_turn(modifier)}$onto';
      case 'fork':
        return 'عالمفرق ${_keep(modifier)}$onto';
      case 'merge':
        return 'ادخل عالطريق$onto';
      case 'on ramp':
        return 'خود المدخل$onto';
      case 'off ramp':
        return 'خود المخرج$onto';
      case 'continue' || 'new name':
        return modifier == null || modifier == 'straight'
            ? 'كمّل دغري$onto'
            : '${_turn(modifier)}$onto';
      default:
        return '${_turn(modifier)}$onto';
    }
  }

  IconData get icon => switch ((type, modifier)) {
    ('arrive', _) => Icons.flag,
    ('depart', _) => Icons.navigation,
    ('roundabout' || 'rotary' || 'exit roundabout' || 'exit rotary', _) =>
      Icons.roundabout_right,
    ('merge', _) => Icons.merge,
    ('fork', 'left' || 'slight left' || 'sharp left') => Icons.fork_left,
    ('fork', _) => Icons.fork_right,
    (_, 'right') => Icons.turn_right,
    (_, 'left') => Icons.turn_left,
    (_, 'slight right') => Icons.turn_slight_right,
    (_, 'slight left') => Icons.turn_slight_left,
    (_, 'sharp right') => Icons.turn_sharp_right,
    (_, 'sharp left') => Icons.turn_sharp_left,
    (_, 'uturn') => Icons.u_turn_left,
    _ => Icons.straight,
  };

  static String _turn(String? modifier) => switch (modifier) {
    'right' => 'لفّ يمين',
    'left' => 'لفّ يسار',
    'slight right' => 'ميل يمين',
    'slight left' => 'ميل يسار',
    'sharp right' => 'لفّ يمين حادّ',
    'sharp left' => 'لفّ يسار حادّ',
    'uturn' => 'ارجع بالعكس',
    _ => 'كمّل دغري',
  };

  static String _keep(String? modifier) => switch (modifier) {
    'left' || 'slight left' || 'sharp left' => 'خليك عاليسار',
    'right' || 'slight right' || 'sharp right' => 'خليك عاليمين',
    _ => 'كمّل دغري',
  };

  static String _ordinal(int n) => switch (n) {
    1 => 'الأول',
    2 => 'التاني',
    3 => 'التالت',
    4 => 'الرابع',
    5 => 'الخامس',
    6 => 'السادس',
    _ => 'رقم $n',
  };
}

/// One end of a trip: a place, or the user's live location.
class Endpoint {
  const Endpoint.myLocation() : place = null;
  const Endpoint.place(Place this.place);

  final Place? place;

  bool get isMyLocation => place == null;
  String get label => place?.name ?? 'موقعك الحالي';

  @override
  bool operator ==(Object other) =>
      other is Endpoint && other.place?.id == place?.id;

  @override
  int get hashCode => place?.id.hashCode ?? 0;
}

/// A spot the user dropped a pin on.
Place pinnedPlace(LatLng at) => Place(
  id: 'pin:${at.latitude.toStringAsFixed(5)},${at.longitude.toStringAsFixed(5)}',
  name: 'نقطة على الخريطة',
  category: PlaceCategory.other,
  location: at,
);
