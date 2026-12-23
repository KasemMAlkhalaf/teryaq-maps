import 'package:flutter/material.dart';

/// Base map appearance.
///
/// Satellite imagery comes from Esri's public World Imagery service, which is
/// fine for development but needs an ArcGIS account (or another licensed
/// imagery provider) before public release.
enum MapStyle {
  standard('عادية', Icons.map_outlined),
  satellite('قمر صناعي', Icons.satellite_alt),

  /// Satellite imagery with place and road labels on top.
  hybrid('هجينة', Icons.layers);

  const MapStyle(this.label, this.icon);

  final String label;
  final IconData icon;

  bool get usesImagery => this != standard;

  List<String> get attributions => usesImagery
      ? const [
          'Esri, Maxar, Earthstar Geographics',
          'OpenStreetMap contributors',
        ]
      : [if (mapTilerKey.isNotEmpty) 'MapTiler', 'OpenStreetMap contributors'];
}

/// MapTiler API key, given at build time:
/// `flutter build ... --dart-define=MAPTILER_KEY=...` (never committed).
/// With a key the standard map uses MapTiler's sharp double-resolution
/// street tiles (place names in the local language, Arabic in Syria);
/// without one it falls back to the plain OpenStreetMap tiles.
const mapTilerKey = String.fromEnvironment('MAPTILER_KEY');

const osmTilesUrl = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';

/// 512 px images on the usual 256 px grid: same text size, twice as sharp.
const mapTilerStreetsUrl =
    'https://api.maptiler.com/maps/streets-v2/256/{z}/{x}/{y}@2x.png?key=$mapTilerKey';

/// The street map used by the standard style and the place picker.
const standardTilesUrl = mapTilerKey == '' ? osmTilesUrl : mapTilerStreetsUrl;
const esriImageryUrl =
    'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}';
const esriLabelsUrl =
    'https://server.arcgisonline.com/ArcGIS/rest/services/Reference/World_Boundaries_and_Places/MapServer/tile/{z}/{y}/{x}';
