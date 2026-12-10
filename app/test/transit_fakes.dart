import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'package:teryaq_app/core/api_client.dart';
import 'package:teryaq_app/features/transit/data/transit_api.dart';
import 'package:teryaq_app/features/transit/models/transit.dart';

const microbus = TransitLineSummary(
  id: 1,
  name: 'مزة جبل – كراجات',
  code: '12',
  type: TransitType.microbus,
  color: Color(0xFFE65100),
  fare: 50,
  operator: 'سرافيس دمشق',
);

const coach = TransitLineSummary(
  id: 2,
  name: 'دمشق – حمص – حماة – حلب',
  type: TransitType.intercity,
  color: Color(0xFF1565C0),
  fare: 650,
  operator: 'ترياق للنقل',
);

const _bridge = TransitStop(
  id: 10,
  name: 'جسر الرئيس',
  city: 'دمشق',
  location: LatLng(33.5122, 36.2904),
  distanceMeters: 120,
  lines: [microbus],
);

/// In-memory Teryaq Transport.
class FakeTransitApi implements TransitApi {
  final sentLocations = <LatLng>[];

  @override
  Future<List<TransitStop>> nearbyStops(LatLng at, {int radius = 1500}) async =>
      const [_bridge];

  @override
  Future<StopDetail> stop(int id) async => const StopDetail(
    stop: _bridge,
    arrivals: [
      Arrival(
        line: microbus,
        plate: 'دمشق 101',
        minutes: 4,
        location: LatLng(33.51, 36.28),
      ),
      Arrival(
        line: microbus,
        plate: 'دمشق 102',
        minutes: 0,
        location: LatLng(33.512, 36.29),
      ),
    ],
    departures: [],
  );

  @override
  Future<List<LineListItem>> lines() async => const [
    LineListItem(
      line: microbus,
      from: 'المزة جبل',
      to: 'كراج البولمان',
      minutes: 40,
      liveVehicles: 3,
    ),
    LineListItem(
      line: coach,
      from: 'كراج البولمان',
      to: 'كراج حلب',
      minutes: 330,
      liveVehicles: 0,
    ),
  ];

  @override
  Future<LineDetail> line(int id) async => LineDetail(
    line: id == coach.id ? coach : microbus,
    stops: const [
      LineStop(
        stop: TransitStop(
          id: 11,
          name: 'المزة جبل',
          city: 'دمشق',
          location: LatLng(33.5072, 36.2395),
        ),
        minutes: 0,
      ),
      LineStop(stop: _bridge, minutes: 17),
      LineStop(
        stop: TransitStop(
          id: 12,
          name: 'كراج البولمان',
          city: 'دمشق',
          location: LatLng(33.541, 36.333),
        ),
        minutes: 40,
      ),
    ],
    vehicles: const [
      LiveVehicle(plate: 'دمشق 101', location: LatLng(33.51, 36.28)),
    ],
    departures: id == coach.id ? const ['06:00', '08:30'] : const [],
  );

  @override
  Future<List<TransitOption>> plan(LatLng from, LatLng to) async => [
    TransitOption.fromJson({
      'total_min': 33,
      'walk_m': 430,
      'fare': 50,
      'transfers': 0,
      'legs': [
        {
          'type': 'walk',
          'from': {'lat': from.latitude, 'lng': from.longitude, 'label': null},
          'to': {'lat': 33.5072, 'lng': 36.2395, 'label': 'المزة جبل'},
          'distance_m': 290,
          'minutes': 4,
        },
        {
          'type': 'ride',
          'line': {
            'id': 1,
            'name': 'مزة جبل – كراجات',
            'code': '12',
            'type': 'microbus',
            'color': '#E65100',
            'fare': 50,
          },
          'board': {
            'id': 10,
            'name': 'المزة جبل',
            'lat': 33.5072,
            'lng': 36.2395,
          },
          'alight': {
            'id': 12,
            'name': 'المرجة',
            'lat': 33.5115,
            'lng': 36.2985,
          },
          'stops': 4,
          'path': [
            [33.5072, 36.2395],
            [33.5115, 36.2985],
          ],
          'minutes': 21,
          'wait_min': 4,
          'next_plate': 'دمشق 101',
          'departs_at': null,
        },
        {
          'type': 'walk',
          'from': {'lat': 33.5115, 'lng': 36.2985, 'label': 'المرجة'},
          'to': {'lat': to.latitude, 'lng': to.longitude, 'label': null},
          'distance_m': 140,
          'minutes': 2,
        },
      ],
    }),
    TransitOption.fromJson({
      'total_min': 52,
      'walk_m': 0,
      'fare': 650,
      'transfers': 0,
      'legs': [
        {
          'type': 'taxi',
          'from': {'lat': from.latitude, 'lng': from.longitude, 'label': null},
          'to': {'lat': 33.541, 'lng': 36.333, 'label': 'كراج البولمان'},
          'distance_m': 7800,
          'minutes': 19,
        },
        {
          'type': 'ride',
          'line': {
            'id': 2,
            'name': 'دمشق – حمص – حماة – حلب',
            'type': 'intercity',
            'color': '#1565C0',
            'fare': 650,
          },
          'board': {
            'id': 12,
            'name': 'كراج البولمان',
            'lat': 33.541,
            'lng': 36.333,
          },
          'alight': {
            'id': 13,
            'name': 'كراج حمص',
            'lat': 34.7468,
            'lng': 36.7137,
          },
          'stops': 1,
          'path': [
            [33.541, 36.333],
            [34.7468, 36.7137],
          ],
          'minutes': 120,
          'wait_min': 13,
          'next_plate': null,
          'departs_at': '2026-11-15T23:00:00+03:00',
        },
      ],
    }),
  ];

  @override
  Future<List<String>> cities() async => const ['حلب', 'حماة', 'حمص', 'دمشق'];

  @override
  Future<List<IntercityTrip>> trips({
    required String from,
    required String to,
    required DateTime date,
  }) async => [
    IntercityTrip.fromJson({
      'line': {
        'id': 2,
        'name': coach.name,
        'type': 'intercity',
        'color': '#1565C0',
        'fare': 650,
        'operator': 'ترياق للنقل',
      },
      'from_stop': 'كراج البولمان',
      'to_stop': 'كراج حلب',
      'departs_at': '2026-11-14T23:00:00+03:00',
      'arrives_at': '2026-11-15T04:30:00+03:00',
      'duration_min': 330,
      'price': 700,
      'seats': 33,
    }),
  ];

  @override
  Future<TrackedVehicle> tracker(String code) async {
    if (code.replaceAll('-', '').toUpperCase() != 'ABCD2345') {
      throw const ApiException(
        'رمز التتبع غير صحيح. اطلب رمزًا جديدًا من إدارة ترياق.',
      );
    }
    return const TrackedVehicle(plate: 'دمشق 101', line: microbus);
  }

  @override
  Future<void> sendTrackerLocation(
    String code,
    LatLng at, {
    double? speedKmh,
  }) async => sentLocations.add(at);
}
