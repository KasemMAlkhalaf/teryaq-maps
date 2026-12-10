import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

enum PlaceCategory {
  restaurant('مطاعم', Icons.restaurant),
  shop('متاجر', Icons.storefront),
  pharmacy('صيدليات', Icons.local_pharmacy),
  hospital('مشافي', Icons.local_hospital),
  landmark('معالم', Icons.account_balance),
  transport('مواقف ونقل', Icons.directions_bus),

  /// Search results that fit none of the above (cities, streets, ...).
  /// Not offered as a filter chip.
  other('مكان', Icons.place);

  static List<PlaceCategory> get filters =>
      values.where((c) => c != other).toList();

  const PlaceCategory(this.label, this.icon);

  final String label;
  final IconData icon;
}

class Place {
  const Place({
    required this.id,
    required this.name,
    required this.category,
    required this.location,
    this.address,
    this.description,
    this.osmRef,
  });

  final String id;
  final String name;
  final PlaceCategory category;
  final LatLng location;
  final String? address;
  final String? description;

  /// OpenStreetMap reference in Nominatim lookup form (e.g. `W315255977`),
  /// when the place came from OSM. Used to fetch extra details.
  final String? osmRef;
}
