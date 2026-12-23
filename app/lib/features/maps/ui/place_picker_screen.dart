import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../data/places_repository.dart';
import '../models/map_style.dart';
import '../models/place.dart';
import '../models/route.dart';

/// Full-screen chooser for one end of a trip: the user's location, a
/// searched place, or a point picked on the map. Pops with an [Endpoint].
class PlacePickerScreen extends StatefulWidget {
  const PlacePickerScreen({
    super.key,
    required this.repository,
    required this.title,
    required this.mapCenter,
    this.showTiles = true,
  });

  final PlacesRepository repository;
  final String title;

  /// Where the "pick on map" view starts.
  final LatLng mapCenter;
  final bool showTiles;

  @override
  State<PlacePickerScreen> createState() => _PlacePickerScreenState();
}

class _PlacePickerScreenState extends State<PlacePickerScreen> {
  final _query = TextEditingController();
  Timer? _debounce;
  List<Place> _results = const [];
  bool _loading = false;
  bool _failed = false;

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    super.dispose();
  }

  void _onChanged(String text) {
    _debounce?.cancel();
    if (text.trim().isEmpty) {
      setState(() {
        _results = const [];
        _loading = false;
      });
      return;
    }
    setState(() => _loading = true);
    _debounce = Timer(const Duration(milliseconds: 600), _search);
  }

  Future<void> _search() async {
    _debounce?.cancel();
    final query = _query.text;
    if (query.trim().isEmpty) return;
    List<Place> results = const [];
    var failed = false;
    try {
      results = await widget.repository.search(query: query);
    } catch (_) {
      failed = true;
    }
    if (!mounted || query != _query.text) return;
    setState(() {
      _results = results;
      _failed = failed;
      _loading = false;
    });
  }

  Future<void> _pickOnMap() async {
    final at = await Navigator.push<LatLng>(
      context,
      MaterialPageRoute(
        builder: (_) => MapPointPicker(
          initialCenter: widget.mapCenter,
          showTiles: widget.showTiles,
        ),
      ),
    );
    if (at != null && mounted) {
      Navigator.pop(context, Endpoint.place(pinnedPlace(at)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasQuery = _query.text.trim().isNotEmpty;
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          controller: _query,
          autofocus: true,
          decoration: InputDecoration(
            hintText: widget.title,
            border: InputBorder.none,
          ),
          textInputAction: TextInputAction.search,
          onChanged: _onChanged,
          onSubmitted: (_) => _search(),
        ),
        bottom: _loading
            ? const PreferredSize(
                preferredSize: Size.fromHeight(2),
                child: LinearProgressIndicator(minHeight: 2),
              )
            : null,
      ),
      body: ListView(
        children: [
          if (!hasQuery) ...[
            ListTile(
              leading: const Icon(Icons.my_location),
              title: const Text('موقعك الحالي'),
              onTap: () => Navigator.pop(context, const Endpoint.myLocation()),
            ),
            ListTile(
              leading: const Icon(Icons.pin_drop_outlined),
              title: const Text('اختيار من الخريطة'),
              onTap: _pickOnMap,
            ),
          ] else if (_results.isEmpty && !_loading)
            ListTile(
              leading: Icon(_failed ? Icons.wifi_off : Icons.search_off),
              title: Text(
                _failed ? 'تعذّر الاتصال بخدمة البحث' : 'لا توجد نتائج',
              ),
            ),
          for (final place in _results)
            ListTile(
              leading: Icon(place.category.icon),
              title: Text(place.name),
              subtitle: Text(
                place.address ?? place.category.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              onTap: () => Navigator.pop(context, Endpoint.place(place)),
            ),
        ],
      ),
    );
  }
}

/// Move the map under a fixed pin, then confirm. Pops with the pin's LatLng.
class MapPointPicker extends StatefulWidget {
  const MapPointPicker({
    super.key,
    required this.initialCenter,
    this.showTiles = true,
  });

  final LatLng initialCenter;
  final bool showTiles;

  @override
  State<MapPointPicker> createState() => _MapPointPickerState();
}

class _MapPointPickerState extends State<MapPointPicker> {
  final _controller = MapController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('حرّك الخريطة لتحدد النقطة')),
      body: Stack(
        alignment: Alignment.center,
        children: [
          FlutterMap(
            mapController: _controller,
            options: MapOptions(
              initialCenter: widget.initialCenter,
              initialZoom: 16,
            ),
            children: [
              if (widget.showTiles)
                TileLayer(
                  urlTemplate: standardTilesUrl,
                  userAgentPackageName: 'com.teryaq.teryaq_app',
                ),
            ],
          ),
          // The pin's tip sits on the map center.
          IgnorePointer(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 44),
              child: Icon(Icons.location_on, size: 48, color: scheme.error),
            ),
          ),
          PositionedDirectional(
            start: 16,
            end: 16,
            bottom: 24,
            child: SafeArea(
              child: FilledButton.icon(
                icon: const Icon(Icons.check),
                label: const Text('تأكيد الموقع'),
                onPressed: () =>
                    Navigator.pop(context, _controller.camera.center),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
