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
      : const ['OpenStreetMap contributors'];
}

const osmTilesUrl = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
const esriImageryUrl =
    'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}';
const esriLabelsUrl =
    'https://server.arcgisonline.com/ArcGIS/rest/services/Reference/World_Boundaries_and_Places/MapServer/tile/{z}/{y}/{x}';
