import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';

import 'package:teryaq_app/core/format.dart';
import 'package:teryaq_app/features/maps/data/routing_service.dart';
import 'package:teryaq_app/features/maps/models/route.dart';
import 'package:teryaq_app/features/maps/models/route_progress.dart';

const _from = LatLng(33.5138, 36.2965);
const _to = LatLng(33.5116, 36.3066);

OsrmRoutingService _service(Object body, {void Function(Uri)? onRequest}) =>
    OsrmRoutingService(
      client: MockClient((request) async {
        onRequest?.call(request.url);
        return http.Response.bytes(utf8.encode(jsonEncode(body)), 200);
      }),
    );

void main() {
  test('parses an OSRM route and uses lon,lat order', () async {
    late Uri uri;
    final service = _service({
      'code': 'Ok',
      'routes': [
        {
          'distance': 1624.2,
          'duration': 217.1,
          'geometry': {
            'coordinates': [
              [36.2965, 33.5138],
              [36.3066, 33.5116],
            ],
          },
        },
      ],
    }, onRequest: (u) => uri = u);

    final route = await service.route(_from, _to, TravelMode.walking);

    expect(uri.path, contains('routed-foot/route/v1/foot/36.2965,33.5138;'));
    expect(route.points.first, _from);
    expect(route.distanceMeters, 1624.2);
    expect(route.duration, const Duration(seconds: 217));
  });

  test('reads turn-by-turn steps and says them in Arabic', () async {
    late Uri uri;
    final service = _service({
      'code': 'Ok',
      'routes': [
        {
          'distance': 900.0,
          'duration': 120.0,
          'geometry': {
            'coordinates': [
              [36.2965, 33.5138],
              [36.3066, 33.5116],
            ],
          },
          'legs': [
            {
              'steps': [
                {
                  'name': 'شارع الثورة',
                  'maneuver': {
                    'type': 'depart',
                    'location': [36.2965, 33.5138],
                  },
                },
                {
                  'name': 'شارع بغداد',
                  'maneuver': {
                    'type': 'turn',
                    'modifier': 'right',
                    'location': [36.30, 33.513],
                  },
                },
                {
                  'name': '',
                  'maneuver': {
                    'type': 'roundabout',
                    'exit': 2,
                    'location': [36.303, 33.512],
                  },
                },
                {
                  'name': '',
                  'maneuver': {
                    'type': 'arrive',
                    'location': [36.3066, 33.5116],
                  },
                },
              ],
            },
          ],
        },
      ],
    }, onRequest: (u) => uri = u);

    final route = await service.route(_from, _to, TravelMode.driving);

    expect(uri.queryParameters['steps'], 'true');
    expect(route.steps.map((s) => s.instruction), [
      'انطلق على شارع الثورة',
      'لفّ يمين على شارع بغداد',
      'بالدوّار خود المخرج التاني',
      'وصلت لوجهتك',
    ]);
    expect(route.steps[1].location, const LatLng(33.513, 36.30));
  });

  test('progress along a route: next turn, what is left, leaving it', () {
    // A straight east-west road ~930 m long, with a turn half way.
    const a = LatLng(33.5, 36.29);
    const mid = LatLng(33.5, 36.295);
    const b = LatLng(33.5, 36.30);
    final route = RouteResult(
      mode: TravelMode.driving,
      points: const [a, mid, b],
      distanceMeters: 930,
      duration: const Duration(minutes: 4),
      steps: const [
        RouteStep(type: 'depart', location: a),
        RouteStep(type: 'turn', modifier: 'left', location: mid),
        RouteStep(type: 'arrive', location: b),
      ],
    );

    final start = RouteProgress.of(route, const LatLng(33.50005, 36.291));
    expect(start.next!.modifier, 'left');
    expect(start.toNext, closeTo(370, 15));
    expect(start.remainingMeters, closeTo(835, 15));
    expect(start.remainingTime.inSeconds, closeTo(215, 5));
    expect(start.offRoute, isFalse);
    expect(start.arrived, isFalse);

    final past = RouteProgress.of(route, const LatLng(33.5, 36.297));
    expect(past.next!.isArrival, isTrue);

    expect(
      RouteProgress.of(route, const LatLng(33.502, 36.293)).offRoute,
      isTrue,
    );
    expect(
      RouteProgress.of(route, const LatLng(33.5, 36.2998)).arrived,
      isTrue,
    );
  });

  test('reports when there is no route', () async {
    final service = _service({'code': 'NoRoute', 'routes': []});
    expect(
      service.route(_from, _to, TravelMode.driving),
      throwsA(isA<RouteUnavailable>()),
    );
  });

  test('formats Arabic durations and distances', () {
    expect(formatDuration(const Duration(seconds: 217)), '4 د');
    expect(formatDuration(const Duration(minutes: 112)), '1 س 52 د');
    expect(formatDuration(const Duration(hours: 2)), '2 س');
    expect(formatDistance(850), '850 م');
    expect(formatDistance(1624), '1.6 كم');
    expect(formatDistance(160722), '161 كم');
  });
}
