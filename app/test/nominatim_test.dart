import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:teryaq_app/features/maps/data/nominatim_places_repository.dart';
import 'package:teryaq_app/features/maps/data/places_repository.dart';
import 'package:teryaq_app/features/maps/models/place.dart';

const _aleppoCitadel = {
  'osm_type': 'way',
  'osm_id': 123,
  'lat': '36.1993',
  'lon': '37.1627',
  'category': 'historic',
  'type': 'castle',
  'name': 'قلعة حلب',
  'display_name': 'قلعة حلب, حلب القديمة, حلب, سوريا',
};

const _pharmacy = {
  'osm_type': 'node',
  'osm_id': 7,
  'lat': '36.2',
  'lon': '37.15',
  'category': 'amenity',
  'type': 'pharmacy',
  'name': 'صيدلية الشفاء',
  'display_name': 'صيدلية الشفاء, حلب, سوريا',
};

NominatimPlacesRepository _repo(
  List<Map<String, Object>> body, {
  void Function(http.Request)? onRequest,
  int status = 200,
}) {
  return NominatimPlacesRepository(
    minInterval: Duration.zero,
    client: MockClient((request) async {
      onRequest?.call(request);
      return http.Response.bytes(utf8.encode(jsonEncode(body)), status);
    }),
  );
}

void main() {
  test('queries Syria in Arabic and parses results', () async {
    late Uri uri;
    final repo = _repo([_aleppoCitadel], onRequest: (r) => uri = r.url);

    final results = await repo.search(query: 'قلعة حلب');

    expect(uri.queryParameters['countrycodes'], 'sy');
    expect(uri.queryParameters['accept-language'], 'ar');
    expect(results, hasLength(1));
    final place = results.single;
    expect(place.id, 'osm-way-123');
    expect(place.name, 'قلعة حلب');
    expect(place.category, PlaceCategory.landmark);
    expect(place.address, 'حلب القديمة، حلب، سوريا');
    expect(place.location.latitude, closeTo(36.1993, 1e-6));
  });

  test('filters by category', () async {
    final repo = _repo([_aleppoCitadel, _pharmacy]);
    final results = await repo.search(
      query: 'حلب',
      category: PlaceCategory.pharmacy,
    );
    expect(results.map((p) => p.name), ['صيدلية الشفاء']);
  });

  test('skips network for very short queries', () async {
    var calls = 0;
    final repo = _repo([_aleppoCitadel], onRequest: (_) => calls++);
    expect(await repo.search(query: 'ق'), isEmpty);
    expect(calls, 0);
  });

  test('combined repo keeps local results when remote fails', () async {
    final repo = CombinedPlacesRepository(
      local: InMemoryPlacesRepository(),
      remote: _repo([], status: 503),
    );
    final results = await repo.search(query: 'قلعة');
    expect(results.map((p) => p.id), contains('damascus-citadel'));
  });

  test('combined repo appends remote results after local ones', () async {
    final repo = CombinedPlacesRepository(
      local: InMemoryPlacesRepository(),
      remote: _repo([_aleppoCitadel]),
    );
    final results = await repo.search(query: 'قلعة');
    expect(results.first.id, 'damascus-citadel');
    expect(results.last.name, 'قلعة حلب');
  });
}
