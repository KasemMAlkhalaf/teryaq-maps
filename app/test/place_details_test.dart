import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:teryaq_app/features/maps/data/place_details_service.dart';
import 'package:teryaq_app/features/maps/data/reviews_repository.dart';
import 'package:teryaq_app/features/maps/models/place.dart';
import 'package:teryaq_app/features/maps/models/place_extras.dart';

const _mosque = Place(
  id: 'osm-way-1',
  name: 'الجامع الأموي',
  category: PlaceCategory.landmark,
  location: LatLng(33.5116, 36.3066),
  osmRef: 'W1',
);

http.Response _json(Object body) =>
    http.Response.bytes(utf8.encode(jsonEncode(body)), 200);

void main() {
  test('combines OSM tags, Wikidata description and Commons photo', () async {
    final hosts = <String>[];
    final service = OsmPlaceDetailsService(
      client: MockClient((request) async {
        final url = request.url;
        hosts.add(url.host);
        switch (url.host) {
          case 'nominatim.openstreetmap.org':
            expect(url.path, '/lookup');
            expect(url.queryParameters['osm_ids'], 'W1');
            return _json([
              {
                'extratags': {
                  'wikidata': 'Q183562',
                  'opening_hours': '24/7',
                  'contact:phone': '+963 11 1;+963 11 2',
                },
              },
            ]);
          case 'www.wikidata.org':
            return _json({
              'entities': {
                'Q183562': {
                  'descriptions': {
                    'ar': {'value': 'مسجد في دمشق'},
                  },
                  'claims': {
                    'P18': [
                      {
                        'mainsnak': {
                          'datavalue': {'value': 'Ommayyad masjed.jpg'},
                        },
                      },
                    ],
                  },
                },
              },
            });
          case 'commons.wikimedia.org':
            expect(url.queryParameters['titles'], 'File:Ommayyad masjed.jpg');
            return _json({
              'query': {
                'pages': {
                  '1': {
                    'imageinfo': [
                      {
                        'thumburl': 'https://thumb.example/mosque.jpg',
                        'extmetadata': {
                          'Artist': {'value': '<a href="x">Someone</a>'},
                          'LicenseShortName': {'value': 'CC BY-SA 4.0'},
                        },
                      },
                    ],
                  },
                },
              },
            });
        }
        return http.Response('not found', 404);
      }),
    );

    final extras = await service.details(_mosque);

    expect(extras.description, 'مسجد في دمشق');
    expect(extras.phone, '+963 11 1');
    expect(extras.openingHours, '24/7');
    expect(extras.photo?.url, 'https://thumb.example/mosque.jpg');
    expect(extras.photo?.credit, 'Someone · CC BY-SA 4.0 · Wikimedia Commons');

    // Second open is served from cache.
    hosts.clear();
    await service.details(_mosque);
    expect(hosts, isEmpty);
  });

  test('curated places are matched by name near their location', () async {
    late Uri uri;
    final service = OsmPlaceDetailsService(
      client: MockClient((request) async {
        uri = request.url;
        return _json([]);
      }),
    );
    const curated = Place(
      id: 'damascus-citadel',
      name: 'قلعة دمشق',
      category: PlaceCategory.landmark,
      location: LatLng(33.5117, 36.3018),
    );

    final extras = await service.details(curated);

    expect(uri.path, '/search');
    expect(uri.queryParameters['q'], 'قلعة دمشق');
    expect(uri.queryParameters['bounded'], '1');
    expect(extras.photo, isNull);
  });

  test('network failure yields empty details instead of throwing', () async {
    final service = OsmPlaceDetailsService(
      client: MockClient((_) async => throw http.ClientException('offline')),
    );
    final extras = await service.details(_mosque);
    expect(extras.phone, isNull);
  });

  test('local reviews persist newest first', () async {
    SharedPreferences.setMockInitialValues({});
    final repo = LocalReviewsRepository();
    await repo.add('p', Review(rating: 5, createdAt: DateTime(2026, 1, 1)));
    await repo.add(
      'p',
      Review(rating: 2, text: 'زحمة', createdAt: DateTime(2026, 2, 1)),
    );

    final reviews = await LocalReviewsRepository().reviewsFor('p');
    expect(reviews.map((r) => r.rating), [2, 5]);
    expect(reviews.first.text, 'زحمة');
    expect(reviews.averageRating, 3.5);
    expect(await repo.reviewsFor('other'), isEmpty);
  });

  test('opening hours are shown in Arabic', () {
    expect(formatOpeningHours('24/7'), 'مفتوح على مدار الساعة');
    expect(
      formatOpeningHours('Mo-Fr 08:00-16:00; Su off'),
      'الإثنين – الجمعة 08:00 – 16:00\nالأحد مغلق',
    );
  });
}
