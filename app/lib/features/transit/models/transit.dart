import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

enum TransitType {
  microbus('سرفيس', Icons.airport_shuttle),
  cityBus('باص داخلي', Icons.directions_bus),
  intercity('بين المحافظات', Icons.directions_bus_filled);

  const TransitType(this.label, this.icon);

  final String label;
  final IconData icon;

  static TransitType fromJson(String? value) => switch (value) {
    'microbus' => microbus,
    'city_bus' => cityBus,
    _ => intercity,
  };
}

LatLng _latLng(Map<String, dynamic> json) =>
    LatLng((json['lat'] as num).toDouble(), (json['lng'] as num).toDouble());

Color _color(String? hex) {
  final value = int.tryParse((hex ?? '').replaceFirst('#', ''), radix: 16);
  return value == null ? const Color(0xFF0B7A6E) : Color(0xFF000000 | value);
}

/// "2026-11-14T10:30:00+03:00" -> "10:30", in Syria's time whatever the
/// phone's time zone is.
String clockOf(String iso) => iso.length >= 16 ? iso.substring(11, 16) : iso;

class TransitLineSummary {
  const TransitLineSummary({
    required this.id,
    required this.name,
    required this.type,
    required this.color,
    required this.fare,
    this.code,
    this.operator,
  });

  factory TransitLineSummary.fromJson(Map<String, dynamic> json) =>
      TransitLineSummary(
        id: json['id'] as int,
        name: json['name'] as String,
        code: json['code'] as String?,
        type: TransitType.fromJson(json['type'] as String?),
        operator: json['operator'] as String?,
        color: _color(json['color'] as String?),
        fare: json['fare'] as int? ?? 0,
      );

  final int id;
  final String name;
  final String? code;
  final TransitType type;
  final String? operator;
  final Color color;
  final int fare;
}

class TransitStop {
  const TransitStop({
    required this.id,
    required this.name,
    required this.city,
    required this.location,
    this.distanceMeters,
    this.lines = const [],
  });

  factory TransitStop.fromJson(Map<String, dynamic> json) => TransitStop(
    id: json['id'] as int,
    name: json['name'] as String,
    city: json['city'] as String? ?? '',
    location: _latLng(json),
    distanceMeters: (json['distance_m'] as num?)?.toDouble(),
    lines: [
      for (final l in json['lines'] as List? ?? const [])
        TransitLineSummary.fromJson(l as Map<String, dynamic>),
    ],
  );

  final int id;
  final String name;
  final String city;
  final LatLng location;
  final double? distanceMeters;
  final List<TransitLineSummary> lines;
}

/// A live vehicle heading to a stop.
class Arrival {
  const Arrival({
    required this.line,
    required this.plate,
    required this.minutes,
    required this.location,
  });

  factory Arrival.fromJson(Map<String, dynamic> json) => Arrival(
    line: TransitLineSummary.fromJson(json['line'] as Map<String, dynamic>),
    plate: json['plate'] as String,
    minutes: json['eta_min'] as int,
    location: _latLng(json),
  );

  final TransitLineSummary line;
  final String plate;
  final int minutes;
  final LatLng location;
}

class ScheduledDeparture {
  const ScheduledDeparture({required this.line, required this.departsAt});

  factory ScheduledDeparture.fromJson(Map<String, dynamic> json) =>
      ScheduledDeparture(
        line: TransitLineSummary.fromJson(json['line'] as Map<String, dynamic>),
        departsAt: clockOf(json['departs_at'] as String),
      );

  final TransitLineSummary line;

  /// "HH:mm", Syria time.
  final String departsAt;
}

class StopDetail {
  const StopDetail({
    required this.stop,
    required this.arrivals,
    required this.departures,
  });

  factory StopDetail.fromJson(Map<String, dynamic> json) => StopDetail(
    stop: TransitStop.fromJson(json['stop'] as Map<String, dynamic>),
    arrivals: [
      for (final a in json['arrivals'] as List)
        Arrival.fromJson(a as Map<String, dynamic>),
    ],
    departures: [
      for (final d in json['departures'] as List? ?? const [])
        ScheduledDeparture.fromJson(d as Map<String, dynamic>),
    ],
  );

  final TransitStop stop;
  final List<Arrival> arrivals;
  final List<ScheduledDeparture> departures;
}

class LineStop {
  const LineStop({required this.stop, required this.minutes});

  final TransitStop stop;
  final int minutes;
}

class LiveVehicle {
  const LiveVehicle({required this.plate, required this.location});

  final String plate;
  final LatLng location;
}

class LineDetail {
  const LineDetail({
    required this.line,
    required this.stops,
    required this.vehicles,
    this.departures = const [],
  });

  factory LineDetail.fromJson(Map<String, dynamic> json) => LineDetail(
    line: TransitLineSummary.fromJson(json),
    stops: [
      for (final s in json['stops'] as List)
        LineStop(
          stop: TransitStop.fromJson(s as Map<String, dynamic>),
          minutes: s['minutes'] as int,
        ),
    ],
    vehicles: [
      for (final v in json['vehicles'] as List)
        LiveVehicle(
          plate: (v as Map<String, dynamic>)['plate'] as String,
          location: _latLng(v),
        ),
    ],
    departures: [for (final d in json['departures'] as List? ?? const []) '$d'],
  );

  final TransitLineSummary line;
  final List<LineStop> stops;
  final List<LiveVehicle> vehicles;

  /// "HH:mm" timetable for intercity lines.
  final List<String> departures;

  int get totalMinutes => stops.isEmpty ? 0 : stops.last.minutes;
}

class LineListItem {
  const LineListItem({
    required this.line,
    required this.from,
    required this.to,
    required this.minutes,
    required this.liveVehicles,
  });

  factory LineListItem.fromJson(Map<String, dynamic> json) => LineListItem(
    line: TransitLineSummary.fromJson(json),
    from: json['from'] as String? ?? '',
    to: json['to'] as String? ?? '',
    minutes: json['minutes'] as int? ?? 0,
    liveVehicles: json['live_vehicles'] as int? ?? 0,
  );

  final TransitLineSummary line;
  final String from;
  final String to;
  final int minutes;
  final int liveVehicles;
}

class IntercityTrip {
  const IntercityTrip({
    required this.line,
    required this.fromStop,
    required this.toStop,
    required this.departsAt,
    required this.arrivesAt,
    required this.nextDay,
    required this.duration,
    required this.price,
    this.seats,
  });

  factory IntercityTrip.fromJson(Map<String, dynamic> json) {
    final departs = json['departs_at'] as String;
    final arrives = json['arrives_at'] as String;
    return IntercityTrip(
      line: TransitLineSummary.fromJson(json['line'] as Map<String, dynamic>),
      fromStop: json['from_stop'] as String,
      toStop: json['to_stop'] as String,
      departsAt: clockOf(departs),
      arrivesAt: clockOf(arrives),
      nextDay: arrives.substring(0, 10) != departs.substring(0, 10),
      duration: Duration(minutes: json['duration_min'] as int),
      price: json['price'] as int,
      seats: json['seats'] as int?,
    );
  }

  final TransitLineSummary line;
  final String fromStop;
  final String toStop;
  final String departsAt;
  final String arrivesAt;

  /// Arrives after midnight.
  final bool nextDay;
  final Duration duration;
  final int price;
  final int? seats;
}

class TrackedVehicle {
  const TrackedVehicle({required this.plate, this.line});

  factory TrackedVehicle.fromJson(Map<String, dynamic> json) => TrackedVehicle(
    plate: json['plate'] as String,
    line: json['line'] == null
        ? null
        : TransitLineSummary.fromJson(json['line'] as Map<String, dynamic>),
  );

  final String plate;
  final TransitLineSummary? line;
}

enum LegType { walk, taxi, ride }

/// One step of a public-transport trip.
class PlanLeg {
  const PlanLeg({
    required this.type,
    required this.from,
    required this.to,
    required this.minutes,
    this.fromLabel,
    this.toLabel,
    this.distanceMeters = 0,
    this.line,
    this.stops = 0,
    this.path = const [],
    this.waitMinutes = 0,
    this.nextPlate,
    this.departsAt,
    this.boardStopId,
  });

  factory PlanLeg.fromJson(Map<String, dynamic> json) {
    final type = LegType.values.byName(json['type'] as String);
    if (type == LegType.ride) {
      final board = json['board'] as Map<String, dynamic>;
      final alight = json['alight'] as Map<String, dynamic>;
      return PlanLeg(
        type: type,
        from: _latLng(board),
        to: _latLng(alight),
        fromLabel: board['name'] as String,
        toLabel: alight['name'] as String,
        minutes: json['minutes'] as int,
        line: TransitLineSummary.fromJson(json['line'] as Map<String, dynamic>),
        stops: json['stops'] as int,
        path: [
          for (final p in json['path'] as List)
            LatLng(
              ((p as List)[0] as num).toDouble(),
              (p[1] as num).toDouble(),
            ),
        ],
        waitMinutes: json['wait_min'] as int? ?? 0,
        nextPlate: json['next_plate'] as String?,
        departsAt: json['departs_at'] == null
            ? null
            : clockOf(json['departs_at'] as String),
        boardStopId: board['id'] as int?,
      );
    }
    final from = json['from'] as Map<String, dynamic>;
    final to = json['to'] as Map<String, dynamic>;
    return PlanLeg(
      type: type,
      from: _latLng(from),
      to: _latLng(to),
      fromLabel: from['label'] as String?,
      toLabel: to['label'] as String?,
      minutes: json['minutes'] as int,
      distanceMeters: (json['distance_m'] as num).toDouble(),
    );
  }

  final LegType type;
  final LatLng from;
  final LatLng to;

  /// Stop names (null for the trip's own start/end).
  final String? fromLabel;
  final String? toLabel;
  final int minutes;
  final double distanceMeters;

  // Ride legs only.
  final TransitLineSummary? line;
  final int stops;
  final List<LatLng> path;

  /// Minutes to wait at the stop after getting there.
  final int waitMinutes;

  /// The live vehicle to catch, when one is known.
  final String? nextPlate;

  /// Timetabled departure ("HH:mm") for intercity lines.
  final String? departsAt;

  /// Stop to open for live arrivals (ride legs).
  final int? boardStopId;
}

/// A way to make the trip by public transport.
class TransitOption {
  const TransitOption({
    required this.totalMinutes,
    required this.walkMeters,
    required this.fare,
    required this.transfers,
    required this.legs,
  });

  factory TransitOption.fromJson(Map<String, dynamic> json) => TransitOption(
    totalMinutes: json['total_min'] as int,
    walkMeters: (json['walk_m'] as num).toDouble(),
    fare: json['fare'] as int,
    transfers: json['transfers'] as int,
    legs: [
      for (final l in json['legs'] as List)
        PlanLeg.fromJson(l as Map<String, dynamic>),
    ],
  );

  final int totalMinutes;
  final double walkMeters;
  final int fare;
  final int transfers;
  final List<PlanLeg> legs;

  Iterable<PlanLeg> get rides => legs.where((l) => l.type == LegType.ride);
}
