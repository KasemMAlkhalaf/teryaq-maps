import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../models/place.dart';
import '../models/place_extras.dart';

abstract class PlaceDetailsService {
  /// Never throws: returns whatever could be found (possibly
  /// [PlaceExtras.empty]) so the details sheet always renders.
  Future<PlaceExtras> details(Place place);
}

/// Contact info and opening hours from OpenStreetMap tags (via Nominatim),
/// plus an Arabic description and a photo from Wikidata / Wikimedia Commons
/// when the OSM object links to Wikidata.
class OsmPlaceDetailsService implements PlaceDetailsService {
  OsmPlaceDetailsService({
    http.Client? client,
    this.nominatimUrl = 'https://nominatim.openstreetmap.org',
  }) : _client = client ?? http.Client();

  final http.Client _client;
  final String nominatimUrl;
  final _cache = <String, PlaceExtras>{};

  // Browsers forbid setting User-Agent; they send Referer instead.
  Map<String, String>? get _headers =>
      kIsWeb ? null : const {'User-Agent': 'TeryaqApp/1.0 (dev)'};

  @override
  Future<PlaceExtras> details(Place place) async {
    final cached = _cache[place.id];
    if (cached != null) return cached;

    Map<String, String> tags;
    try {
      tags = await _osmTags(place);
    } catch (_) {
      return PlaceExtras.empty; // Not cached: retry next time it's opened.
    }

    String? description = tags['description:ar'];
    String? photoFile = _commonsFile(tags['wikimedia_commons']);
    final wikidata = tags['wikidata'];
    if (wikidata != null && RegExp(r'^Q\d+$').hasMatch(wikidata)) {
      try {
        final entity = await _wikidata(wikidata);
        description ??= entity.description;
        photoFile ??= entity.imageFile;
      } catch (_) {}
    }

    PlacePhoto? photo;
    if (photoFile != null) {
      try {
        photo = await _commonsPhoto(photoFile);
      } catch (_) {}
    }

    final extras = PlaceExtras(
      phone: _first(tags['phone'] ?? tags['contact:phone']),
      website: tags['website'] ?? tags['contact:website'],
      openingHours: tags['opening_hours'],
      description: description,
      photo: photo,
    );
    _cache[place.id] = extras;
    return extras;
  }

  /// OSM tags for [place]: a direct lookup when it came from OSM, otherwise a
  /// name search restricted to ~500 m around it (for curated places).
  Future<Map<String, String>> _osmTags(Place place) async {
    final Uri uri;
    if (place.osmRef != null) {
      uri = Uri.parse('$nominatimUrl/lookup').replace(
        queryParameters: {
          'osm_ids': place.osmRef,
          'format': 'jsonv2',
          'extratags': '1',
        },
      );
    } else {
      const d = 0.005;
      final p = place.location;
      uri = Uri.parse('$nominatimUrl/search').replace(
        queryParameters: {
          'q': place.name,
          'format': 'jsonv2',
          'extratags': '1',
          'limit': '1',
          'bounded': '1',
          'viewbox':
              '${p.longitude - d},${p.latitude + d},${p.longitude + d},${p.latitude - d}',
        },
      );
    }
    final results = await _getJson(uri, headers: _headers) as List;
    if (results.isEmpty) return const {};
    final extratags = (results.first as Map<String, dynamic>)['extratags'];
    return extratags is Map
        ? extratags.map((k, v) => MapEntry('$k', '$v'))
        : const {};
  }

  Future<({String? description, String? imageFile})> _wikidata(
    String id,
  ) async {
    final uri = Uri.https('www.wikidata.org', '/w/api.php', {
      'action': 'wbgetentities',
      'ids': id,
      'props': 'claims|descriptions',
      'languages': 'ar',
      'format': 'json',
      'origin': '*',
    });
    final body = await _getJson(uri) as Map<String, dynamic>;
    final entity = (body['entities'] as Map<String, dynamic>)[id] as Map;
    final descriptions = entity['descriptions'] as Map? ?? const {};
    final p18 = (entity['claims'] as Map?)?['P18'] as List?;
    return (
      description: (descriptions['ar'] as Map?)?['value'] as String?,
      imageFile: p18 == null || p18.isEmpty
          ? null
          : p18.first['mainsnak']?['datavalue']?['value'] as String?,
    );
  }

  Future<PlacePhoto?> _commonsPhoto(String file) async {
    final uri = Uri.https('commons.wikimedia.org', '/w/api.php', {
      'action': 'query',
      'titles': 'File:$file',
      'prop': 'imageinfo',
      'iiprop': 'url|extmetadata',
      'iiextmetadatafilter': 'Artist|LicenseShortName',
      'iiurlwidth': '800',
      'format': 'json',
      'origin': '*',
    });
    final body = await _getJson(uri) as Map<String, dynamic>;
    final pages = (body['query']?['pages'] as Map?)?.values;
    final info = pages == null || pages.isEmpty
        ? null
        : (pages.first['imageinfo'] as List?)?.first as Map?;
    final url = info?['thumburl'] as String?;
    if (url == null) return null;

    final meta = info?['extmetadata'] as Map? ?? const {};
    final artist = _stripHtml(meta['Artist']?['value'] as String?);
    final license = meta['LicenseShortName']?['value'] as String?;
    return PlacePhoto(
      url: url,
      credit: [?artist, ?license, 'Wikimedia Commons'].join(' · '),
    );
  }

  Future<Object?> _getJson(Uri uri, {Map<String, String>? headers}) async {
    final response = await _client
        .get(uri, headers: headers)
        .timeout(const Duration(seconds: 10));
    if (response.statusCode != 200) {
      throw http.ClientException('HTTP ${response.statusCode}', uri);
    }
    return jsonDecode(utf8.decode(response.bodyBytes));
  }

  /// OSM `wikimedia_commons` holds `File:Name.jpg` (or a Category, ignored).
  static String? _commonsFile(String? tag) =>
      tag != null && tag.startsWith('File:') ? tag.substring(5) : null;

  /// OSM allows several numbers separated by `;`; dial the first.
  static String? _first(String? value) => value?.split(';').first.trim();

  static String? _stripHtml(String? html) {
    final text = html?.replaceAll(RegExp(r'<[^>]*>'), '').trim();
    return text == null || text.isEmpty ? null : text;
  }
}
