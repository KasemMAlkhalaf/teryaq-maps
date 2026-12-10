import 'package:latlong2/latlong.dart';

import '../../../core/arabic_text.dart';
import '../models/place.dart';

/// Source of places shown on the map. The in-memory implementation is a
/// stand-in until the backend API (Laravel + PostGIS) exists.
abstract class PlacesRepository {
  Future<List<Place>> search({String query = '', PlaceCategory? category});
}

class InMemoryPlacesRepository implements PlacesRepository {
  InMemoryPlacesRepository([List<Place>? places])
    : _places = places ?? damascusDemoPlaces;

  final List<Place> _places;

  @override
  Future<List<Place>> search({
    String query = '',
    PlaceCategory? category,
  }) async {
    final q = normalizeArabic(query);
    return _places.where((p) {
      if (category != null && p.category != category) return false;
      if (q.isEmpty) return true;
      return normalizeArabic(p.name).contains(q) ||
          normalizeArabic(p.address ?? '').contains(q);
    }).toList();
  }
}

const damascusCenter = LatLng(33.5138, 36.2965);

/// Demo data for development. Coordinates are approximate; replace with
/// verified data from the backend before any public release.
const damascusDemoPlaces = <Place>[
  Place(
    id: 'umayyad-mosque',
    name: 'الجامع الأموي',
    category: PlaceCategory.landmark,
    location: LatLng(33.5116, 36.3066),
    address: 'دمشق القديمة',
  ),
  Place(
    id: 'hamidiyah-souq',
    name: 'سوق الحميدية',
    category: PlaceCategory.shop,
    location: LatLng(33.5108, 36.3030),
    address: 'دمشق القديمة',
  ),
  Place(
    id: 'damascus-citadel',
    name: 'قلعة دمشق',
    category: PlaceCategory.landmark,
    location: LatLng(33.5117, 36.3018),
    address: 'دمشق القديمة',
  ),
  Place(
    id: 'bab-touma',
    name: 'باب توما',
    category: PlaceCategory.landmark,
    location: LatLng(33.5137, 36.3157),
    address: 'دمشق القديمة',
  ),
  Place(
    id: 'national-museum',
    name: 'المتحف الوطني',
    category: PlaceCategory.landmark,
    location: LatLng(33.5126, 36.2895),
    address: 'شارع شكري القوتلي',
  ),
  Place(
    id: 'umayyad-square',
    name: 'ساحة الأمويين',
    category: PlaceCategory.landmark,
    location: LatLng(33.5130, 36.2770),
  ),
  Place(
    id: 'marjeh-square',
    name: 'ساحة المرجة',
    category: PlaceCategory.landmark,
    location: LatLng(33.5122, 36.2985),
  ),
  Place(
    id: 'hejaz-station',
    name: 'محطة الحجاز',
    category: PlaceCategory.transport,
    location: LatLng(33.5097, 36.2925),
    address: 'الحجاز',
  ),
  Place(
    id: 'damascus-university',
    name: 'جامعة دمشق',
    category: PlaceCategory.landmark,
    location: LatLng(33.5108, 36.2900),
    address: 'البرامكة',
  ),
  Place(
    id: 'mouwasat-hospital',
    name: 'مشفى المواساة',
    category: PlaceCategory.hospital,
    location: LatLng(33.5090, 36.2700),
    address: 'المزة',
  ),
  Place(
    id: 'demo-pharmacy-1',
    name: 'صيدلية تجريبية',
    category: PlaceCategory.pharmacy,
    location: LatLng(33.5150, 36.2950),
    description: 'مكان تجريبي لأغراض التطوير.',
  ),
  Place(
    id: 'demo-restaurant-1',
    name: 'مطعم تجريبي',
    category: PlaceCategory.restaurant,
    location: LatLng(33.5125, 36.3090),
    description: 'مكان تجريبي لأغراض التطوير.',
  ),
];
