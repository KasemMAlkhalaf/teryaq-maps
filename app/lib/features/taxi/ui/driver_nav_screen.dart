import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/format.dart';
import '../../maps/data/location_service.dart';
import '../../maps/data/routing_service.dart';
import '../../maps/models/map_style.dart';
import '../../maps/models/route.dart';
import '../route_trim.dart';

/// In-app driving directions for the driver, on the same map as the rest of
/// the app: the road to the rider (or to the destination), shrinking as the
/// car moves, with the distance and time left.
class DriverNavScreen extends StatefulWidget {
  const DriverNavScreen({
    super.key,
    required this.routingService,
    required this.locationService,
    required this.target,
    required this.toPickup,
    this.start,
    this.showTiles = true,
  });

  final RoutingService routingService;
  final LocationService locationService;
  final LatLng target;
  final bool toPickup;

  /// The driver's last known position, used until the GPS gives a fix.
  final LatLng? start;

  /// Off in tests (no network).
  final bool showTiles;

  @override
  State<DriverNavScreen> createState() => _DriverNavScreenState();
}

class _DriverNavScreenState extends State<DriverNavScreen> {
  final _map = MapController();
  StreamSubscription<dynamic>? _positions;

  LatLng? _me;
  RouteResult? _route;
  DateTime _routedAt = DateTime.fromMillisecondsSinceEpoch(0);
  bool _routing = false;
  String? _error;
  bool _follow = true;

  static const _distance = Distance();

  @override
  void initState() {
    super.initState();
    _me = widget.start;
    if (_me != null) _reroute();
    _positions = widget.locationService.positions().listen((p) {
      _onMove(LatLng(p.latitude, p.longitude));
    }, onError: (Object _) {});
  }

  @override
  void dispose() {
    _positions?.cancel();
    super.dispose();
  }

  void _onMove(LatLng at) {
    if (!mounted) return;
    setState(() => _me = at);
    if (_follow) _map.move(at, _map.camera.zoom);
    final route = _route;
    // Off the road we planned, or no route yet: ask again (not too often).
    final off = route == null || distanceFromRoute(route.points, at) > 60;
    if (off &&
        DateTime.now().difference(_routedAt) > const Duration(seconds: 10)) {
      _reroute();
    }
  }

  Future<void> _reroute() async {
    final from = _me;
    if (from == null || _routing) return;
    _routing = true;
    _routedAt = DateTime.now();
    try {
      final route = await widget.routingService.route(
        from,
        widget.target,
        TravelMode.driving,
      );
      if (!mounted) return;
      final first = _route == null;
      setState(() {
        _route = route;
        _error = null;
      });
      if (first) _frame();
    } on RouteUnavailable catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'تعذّر حساب الطريق.');
    } finally {
      _routing = false;
    }
  }

  void _frame() {
    final me = _me;
    if (me == null) return;
    _map.fitCamera(
      CameraFit.coordinates(
        coordinates: [me, widget.target, ...?_route?.points],
        padding: const EdgeInsets.fromLTRB(48, 140, 48, 120),
        maxZoom: 17,
      ),
    );
  }

  /// What is left of the route, scaled from the whole by distance covered.
  (double meters, Duration time)? get _left {
    final route = _route;
    final me = _me;
    if (route == null || me == null) return null;
    final rest = remainingRoute(route.points, me);
    var meters = 0.0;
    for (var i = 1; i < rest.length; i++) {
      meters += _distance(rest[i - 1], rest[i]);
    }
    final share = route.distanceMeters <= 0
        ? 1.0
        : (meters / route.distanceMeters).clamp(0.0, 1.0);
    return (meters, route.duration * share);
  }

  void _openExternal() {
    final t = widget.target;
    launchUrl(
      Uri.https('www.google.com', '/maps/dir/', {
        'api': '1',
        'destination': '${t.latitude},${t.longitude}',
        'travelmode': 'driving',
      }),
      mode: LaunchMode.externalApplication,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final me = _me;
    final route = _route;
    final left = _left;
    final arrived = left != null && left.$1 < 40;

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.toPickup ? 'الطريق للراكب' : 'الطريق للوجهة'),
        actions: [
          IconButton(
            tooltip: 'افتح بتطبيق خرائط تاني',
            icon: const Icon(Icons.open_in_new),
            onPressed: _openExternal,
          ),
        ],
      ),
      body: Stack(
        children: [
          FlutterMap(
            mapController: _map,
            options: MapOptions(
              initialCenter: me ?? widget.target,
              initialZoom: 15,
              onPositionChanged: (_, hasGesture) {
                if (hasGesture && _follow) setState(() => _follow = false);
              },
            ),
            children: [
              if (widget.showTiles)
                TileLayer(
                  urlTemplate: standardTilesUrl,
                  userAgentPackageName: 'com.teryaq.teryaq_app',
                ),
              if (route != null && me != null)
                PolylineLayer(
                  polylines: [
                    Polyline(
                      points: remainingRoute(route.points, me),
                      strokeWidth: 7,
                      color: theme.colorScheme.primary,
                      borderStrokeWidth: 2,
                      borderColor: Colors.white,
                    ),
                  ],
                ),
              MarkerLayer(
                markers: [
                  Marker(
                    point: widget.target,
                    width: 40,
                    height: 40,
                    child: widget.toPickup
                        ? const Icon(
                            Icons.person_pin_circle,
                            size: 40,
                            color: Colors.green,
                          )
                        : const Icon(
                            Icons.flag_circle,
                            size: 40,
                            color: Colors.redAccent,
                          ),
                  ),
                  if (me != null)
                    Marker(
                      point: me,
                      width: 40,
                      height: 40,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: Colors.amber.shade600,
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 2),
                          boxShadow: const [
                            BoxShadow(blurRadius: 6, color: Colors.black38),
                          ],
                        ),
                        child: const Icon(
                          Icons.local_taxi,
                          size: 22,
                          color: Colors.black87,
                        ),
                      ),
                    ),
                ],
              ),
              RichAttributionWidget(
                attributions: [
                  for (final a in MapStyle.standard.attributions)
                    TextSourceAttribution(a),
                ],
              ),
            ],
          ),
          PositionedDirectional(
            top: 12,
            start: 12,
            end: 12,
            child: Card(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    Icon(
                      arrived ? Icons.check_circle : Icons.navigation,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(switch ((me, left, _error)) {
                        (null, _, _) => 'عم نحدد موقعك…',
                        (_, _, final String e) when left == null => e,
                        (_, null, _) => 'عم نحسب الطريق…',
                        _ when arrived =>
                          widget.toPickup ? 'وصلت عند الراكب' : 'وصلت',
                        (_, final l?, _) =>
                          '${formatDuration(l.$2)} · ${formatDistance(l.$1)}',
                      }, style: theme.textTheme.titleMedium),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (!_follow && me != null)
            PositionedDirectional(
              bottom: 24,
              end: 16,
              child: FloatingActionButton.small(
                tooltip: 'رجوع لموقعي',
                onPressed: () {
                  setState(() => _follow = true);
                  _map.move(me, 16);
                },
                child: const Icon(Icons.my_location),
              ),
            ),
        ],
      ),
    );
  }
}
