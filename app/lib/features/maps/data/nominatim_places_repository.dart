import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../models/place.dart';
import 'places_repository.dart';

/// Real place search across Syria via OpenStreetMap's public Nominatim API.
///
/// The public instance allows at most one request per second and must not be
/// used for autocomplete-heavy production traffic; switch [baseUrl] to a
/// self-hosted instance (or the Teryaq backend) before public release.
/// Policy: https://operations.osmfoundation.org/policies/nominatim/
class NominatimPlacesRepository implements PlacesRepository {
  NominatimPlacesRepository({
    http.Client? client,
    this.baseUrl = 'https://nominatim.openstreetmap.org',
    this.minInterval = const Duration(seconds: 1),
  }) : _client = client ?? http.Client();

  final http.Client _client;
  final String baseUrl;
  final Duration minInterval;

  DateTime? _lastRequest;

  @override
  Future<List<Place>> search({
    String query = '',
    PlaceCategory? category,
  }) async {
    final q = query.trim();
    if (q.length < 2) return const [];

    await _throttle();

    final uri = Uri.parse('$baseUrl/search').replace(
      queryParameters: {
        'q': q,
        'format': 'jsonv2',
        'countrycodes': 'sy',
        'accept-language': 'ar',
        'limit': '15',
      },
    );
    final response = await _client
        .get(
          uri,
          // Browsers forbid setting User-Agent; they send Referer instead.
          headers: kIsWeb ? null : {'User-Agent': 'TeryaqApp/1.0 (dev)'},
        )
        .timeout(const Duration(seconds: 10));
    if (response.statusCode != 200) {
      throw http.ClientException('Nominatim ${response.statusCode}', uri);
    }

    final results = jsonDecode(utf8.decode(response.bodyBytes)) as List;
    return results
        .cast<Map<String, dynamic>>()
        .map(_toPlace)
        .where((p) => category == null || p.category == category)
        .toList();
  }

  Future<void> _throttle() async {
    final last = _lastRequest;
    if (last != null) {
      final wait = minInterval - DateTime.now().difference(last);
      if (wait > Duration.zero) await Future<void>.delayed(wait);
    }
    _lastRequest = DateTime.now();
  }

  static Place _toPlace(Map<String, dynamic> json) {
    final display = (json['display_name'] as String?) ?? '';
    final rawName = (json['name'] as String?)?.trim() ?? '';
    final name = rawName.isNotEmpty ? rawName : display.split(',').first.trim();
    // display_name starts with the name; keep the rest as the address.
    final parts = display.split(',').map((s) => s.trim()).toList();
    if (parts.isNotEmpty && parts.first == name) parts.removeAt(0);

    return Place(
      id: 'osm-${json['osm_type']}-${json['osm_id']}',
      name: name,
      category: categoryFor(
        json['category'] as String? ?? json['class'] as String? ?? '',
        json['type'] as String? ?? '',
      ),
      location: LatLng(
        double.parse(json['lat'] as String),
        double.parse(json['lon'] as String),
      ),
      address: parts.isEmpty ? null : parts.join('، '),
      osmRef: osmRefFor(json),
    );
  }

  /// `node`/`way`/`relation` + id → Nominatim lookup form, e.g. `W123`.
  static String? osmRefFor(Map<String, dynamic> json) {
    final type = json['osm_type'] as String?;
    final id = json['osm_id'];
    if (type == null || type.isEmpty || id == null) return null;
    return '${type[0].toUpperCase()}$id';
  }

  @visibleForTesting
  static PlaceCategory categoryFor(String osmClass, String osmType) {
    switch (osmClass) {
      case 'shop':
        return PlaceCategory.shop;
      case 'historic':
        return PlaceCategory.landmark;
      case 'railway':
      case 'aeroway':
      case 'public_transport':
        return PlaceCategory.transport;
      case 'highway' when osmType == 'bus_stop':
        return PlaceCategory.transport;
      case 'tourism'
          when const {
            'attraction',
            'museum',
            'monument',
            'viewpoint',
          }.contains(osmType):
        return PlaceCategory.landmark;
      case 'amenity':
        return switch (osmType) {
          'restaurant' || 'cafe' || 'fast_food' => PlaceCategory.restaurant,
          'pharmacy' => PlaceCategory.pharmacy,
          'hospital' || 'clinic' || 'doctors' => PlaceCategory.hospital,
          'bus_station' => PlaceCategory.transport,
          'place_of_worship' || 'university' => PlaceCategory.landmark,
          _ => PlaceCategory.other,
        };
    }
    return PlaceCategory.other;
  }
}

/// Local (curated) places first, then live Nominatim results.
class CombinedPlacesRepository implements PlacesRepository {
  CombinedPlacesRepository({required this.local, required this.remote});

  final PlacesRepository local;
  final PlacesRepository remote;

  @override
  Future<List<Place>> search({
    String query = '',
    PlaceCategory? category,
  }) async {
    final localResults = await local.search(query: query, category: category);
    if (query.trim().isEmpty) return localResults;

    final List<Place> remoteResults;
    try {
      remoteResults = await remote.search(query: query, category: category);
    } catch (_) {
      // Offline or rate-limited: local results are still useful on their own.
      if (localResults.isNotEmpty) return localResults;
      rethrow;
    }

    final localNames = localResults.map((p) => p.name).toSet();
    return [
      ...localResults,
      ...remoteResults.where((p) => !localNames.contains(p.name)),
    ];
  }
}
