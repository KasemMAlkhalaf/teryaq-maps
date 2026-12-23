import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/api_client.dart';
import '../../../core/format.dart';
import '../../auth/data/auth_controller.dart';
import '../../auth/ui/account_button.dart';
import '../../auth/ui/auth_screen.dart';
import '../../taxi/data/ride_controller.dart';
import '../../taxi/models/ride.dart';
import '../../taxi/route_trim.dart';
import '../../taxi/ui/driver_screen.dart';
import '../../taxi/ui/ride_panel.dart';
import '../../taxi/ui/taxi_request_sheet.dart';
import '../../transit/data/transit_api.dart';
import '../../transit/models/transit.dart';
import '../../transit/ui/intercity_screen.dart';
import '../../transit/ui/stop_sheet.dart';
import '../../transit/ui/transit_plan_view.dart';
import '../../transit/ui/tracker_screen.dart';
import '../../transit/ui/transit_widgets.dart';
import '../data/location_service.dart';
import '../data/place_details_service.dart';
import '../data/places_repository.dart';
import '../data/reviews_repository.dart';
import '../data/routing_service.dart';
import '../models/map_style.dart';
import '../models/place.dart';
import '../models/route.dart';
import '../models/route_progress.dart';
import 'place_picker_screen.dart';
import 'widgets/category_chips.dart';
import 'widgets/map_style_sheet.dart';
import 'widgets/navigation_panel.dart';
import 'widgets/place_details_sheet.dart';
import 'widgets/route_panel.dart';

const _distance = Distance();

class MapScreen extends StatefulWidget {
  const MapScreen({
    super.key,
    required this.repository,
    required this.routingService,
    required this.detailsService,
    required this.reviewsRepository,
    required this.auth,
    required this.rides,
    required this.transitApi,
    this.transitRefresh = const Duration(seconds: 10),
    this.locationService = const LocationService(),
    this.showTiles = true,
  });

  final PlacesRepository repository;
  final RoutingService routingService;
  final PlaceDetailsService detailsService;
  final ReviewsRepository reviewsRepository;
  final AuthController auth;
  final RideController rides;
  final TransitApi transitApi;

  /// How often live buses refresh; null turns it off (tests).
  final Duration? transitRefresh;
  final LocationService locationService;

  /// Disabled in widget tests, which have no network access.
  final bool showTiles;

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  final _mapController = MapController();
  final _searchController = TextEditingController();
  final _searchFocus = FocusNode();

  List<Place> _places = const [];
  PlaceCategory? _category;
  Position? _position;
  StreamSubscription<Position>? _positionSub;
  bool _locating = false;
  MapStyle _style = MapStyle.standard;

  Future<void> _chooseStyle() async {
    final style = await showModalBottomSheet<MapStyle>(
      context: context,
      showDragHandle: true,
      builder: (_) => MapStyleSheet(selected: _style),
    );
    if (style != null && mounted) setState(() => _style = style);
  }

  Timer? _debounce;
  bool _searching = false;
  bool _searchFailed = false;

  /// Results stay open after Enter (which drops focus) until the user taps
  /// the map, picks a result, or clears the query.
  bool _resultsOpen = false;

  // Directions: [_directionsOpen] shows the route panel.
  bool _directionsOpen = false;
  Endpoint _routeFrom = const Endpoint.myLocation();
  Endpoint _routeTo = const Endpoint.myLocation();
  TripMode _mode = TripMode.driving;
  final Map<TravelMode, RouteResult> _routes = {};
  bool _routing = false;
  String? _routeError;

  // Public transport and taxi for the same trip.
  List<TransitOption>? _transit;
  String? _transitError;
  int _transitIndex = 0;
  TripQuote? _quote;
  final Map<int, List<LiveVehicle>> _liveVehicles = {};
  Timer? _liveTimer;

  /// Bumped on every change, so slow answers for an old trip are dropped.
  int _routeRequest = 0;

  // Navigation after "بدء": the map follows the user until they pan it.
  bool _navigating = false;
  bool _followUser = true;
  bool _navArrived = false;

  /// The transit step the user is on.
  int _navLeg = 0;
  int _offRouteTicks = 0;
  DateTime? _lastReroute;

  /// The destination place, for its marker.
  Place? get _routeTarget => _directionsOpen ? _routeTo.place : null;

  Future<LatLng?> _ensureLocation() async {
    if (_userLocation != null) return _userLocation;
    await widget.locationService.ensureAccess();
    final position = await widget.locationService.current();
    if (!mounted) return null;
    setState(() => _position = position);
    // Keep following the user while directions are open.
    _positionSub ??= widget.locationService.positions().listen(
      _onPosition,
      // GPS lost or permission revoked: keep the last known position.
      onError: (Object _) {},
    );
    return _userLocation;
  }

  /// Directions from the user's location to [place].
  Future<void> _startDirections(Place place) =>
      _planRoute(const Endpoint.myLocation(), Endpoint.place(place));

  Future<void> _planRoute(Endpoint from, Endpoint to) async {
    final request = ++_routeRequest;
    setState(() {
      _directionsOpen = true;
      _navigating = false;
      _routeFrom = from;
      _routeTo = to;
      _routes.clear();
      _routing = true;
      _routeError = null;
      _resultsOpen = false;
      _transit = null;
      _transitError = null;
      _transitIndex = 0;
      _quote = null;
      _liveVehicles.clear();
    });
    _liveTimer?.cancel();
    bool stale() => !mounted || request != _routeRequest;

    if (from == to) {
      setState(() {
        _routing = false;
        _routeError = 'نقطة الانطلاق والوجهة نفس المكان.';
      });
      return;
    }

    // Only needed when one end is "my location".
    LatLng? me;
    if (from.isMyLocation || to.isMyLocation) {
      try {
        me = await _ensureLocation();
      } on LocationUnavailable catch (e) {
        if (stale()) return;
        setState(() {
          _routing = false;
          _routeError = '${e.message} نحتاج موقعك لحساب المسار.';
        });
        return;
      }
      if (me == null || stale()) return;
    }
    final a = from.place?.location ?? me!;
    final b = to.place?.location ?? me!;
    _loadTransit(a, b, request);
    _loadQuote(a, b, request);

    // Fetch every mode at once so the panel can compare their times.
    await Future.wait([
      for (final mode in TravelMode.values)
        widget.routingService
            .route(a, b, mode)
            .then((r) {
              if (stale()) return;
              setState(() => _routes[mode] = r);
              if (mode == _mode.road) _fitRoute(r);
            })
            .catchError((Object e) {
              if (stale()) return;
              setState(() => _routeError ??= e.toString());
            }),
    ]);
    if (!stale()) setState(() => _routing = false);
  }

  Future<Endpoint?> _pickEndpoint(String title) {
    _closeResults();
    return Navigator.push<Endpoint>(
      context,
      MaterialPageRoute(
        builder: (_) => PlacePickerScreen(
          repository: widget.repository,
          title: title,
          mapCenter: _mapController.camera.center,
          showTiles: widget.showTiles,
        ),
      ),
    );
  }

  Future<void> _editRouteEnd({required bool origin}) async {
    final picked = await _pickEndpoint(
      origin ? 'منين بدك تنطلق؟' : 'لوين رايح؟',
    );
    if (picked == null || !mounted) return;
    origin ? _planRoute(picked, _routeTo) : _planRoute(_routeFrom, picked);
  }

  void _swapRouteEnds() => _planRoute(_routeTo, _routeFrom);

  /// From the search bar: choose where to go, starting from here.
  Future<void> _openPlanner() async {
    final to = await _pickEndpoint('لوين رايح؟');
    if (to != null && mounted) _planRoute(const Endpoint.myLocation(), to);
  }

  void _selectMode(TripMode mode) {
    setState(() => _mode = mode);
    _liveTimer?.cancel();
    if (mode == TripMode.transit) {
      _showTransitOption();
    } else if (_routes[mode.road] case final route?) {
      _fitRoute(route);
    }
  }

  Future<void> _loadTransit(LatLng a, LatLng b, int request) async {
    try {
      final options = await widget.transitApi.plan(a, b);
      if (!mounted || request != _routeRequest) return;
      setState(() => _transit = options);
      if (_mode == TripMode.transit) _showTransitOption();
    } catch (e) {
      if (!mounted || request != _routeRequest) return;
      setState(
        () => _transitError = e is ApiException
            ? e.message
            : 'تعذّر تحميل المواصلات.',
      );
    }
  }

  /// The taxi tab's price; needs an account, so it's skipped when signed out.
  Future<void> _loadQuote(LatLng a, LatLng b, int request) async {
    if (!widget.auth.isSignedIn) return;
    try {
      final quote = await widget.rides.api.quote(a, b);
      if (mounted && request == _routeRequest) setState(() => _quote = quote);
    } catch (_) {
      // The tab still offers ordering, which shows the price itself.
    }
  }

  TransitOption? get _transitOption {
    final options = _transit;
    if (options == null || options.isEmpty) return null;
    return options[_transitIndex.clamp(0, options.length - 1)];
  }

  void _selectTransitOption(int index) {
    setState(() => _transitIndex = index);
    _showTransitOption();
  }

  /// Frames the chosen transit option and keeps its vehicles live on the map.
  void _showTransitOption() {
    _liveTimer?.cancel();
    final option = _transitOption;
    if (option == null) return;
    _mapController.fitCamera(
      CameraFit.coordinates(
        coordinates: [
          for (final leg in option.legs) ...[leg.from, ...leg.path, leg.to],
        ],
        padding: const EdgeInsets.fromLTRB(48, 120, 48, 380),
        maxZoom: 17,
      ),
    );
    _refreshLiveVehicles();
    if (widget.transitRefresh != null) {
      _liveTimer = Timer.periodic(
        widget.transitRefresh!,
        (_) => _refreshLiveVehicles(),
      );
    }
  }

  Future<void> _refreshLiveVehicles() async {
    final option = _transitOption;
    if (option == null || _mode != TripMode.transit) return;
    for (final ride in option.rides) {
      final line = ride.line!;
      if (line.type == TransitType.intercity) continue;
      try {
        final detail = await widget.transitApi.line(line.id);
        if (mounted) setState(() => _liveVehicles[line.id] = detail.vehicles);
      } catch (_) {
        // Next tick retries.
      }
    }
  }

  /// Live arrivals at a ride's boarding stop.
  void _openBoardingStop(PlanLeg leg) => _openStop(
    TransitStop(
      id: leg.boardStopId!,
      name: leg.fromLabel ?? '',
      city: '',
      location: leg.from,
    ),
  );

  void _fitRoute(RouteResult route) {
    _mapController.fitCamera(
      CameraFit.coordinates(
        coordinates: route.points,
        padding: const EdgeInsets.fromLTRB(48, 120, 48, 300),
        maxZoom: 17,
      ),
    );
  }

  void _endDirections() {
    _liveTimer?.cancel();
    setState(() {
      _routeRequest++;
      _directionsOpen = false;
      _navigating = false;
      _routes.clear();
      _routeError = null;
      _transit = null;
      _liveVehicles.clear();
    });
  }

  void _onPosition(Position p) {
    if (!mounted) return;
    setState(() => _position = p);
    if (_navigating) _trackNavigation();
  }

  /// Something to start: a found route, or a transit option.
  bool get _canStart => switch (_mode) {
    TripMode.transit => _transitOption != null,
    TripMode.taxi => false, // ordering is its start
    _ => _routes[_mode.road] != null,
  };

  Future<void> _startNavigation() async {
    final LatLng? me;
    try {
      me = await _ensureLocation();
    } on LocationUnavailable catch (e) {
      if (mounted) _toast('${e.message} لازم نعرف موقعك لنبلّش.');
      return;
    }
    if (me == null || !mounted) return;
    setState(() {
      _navigating = true;
      _followUser = true;
      _navArrived = false;
      _navLeg = 0;
      _offRouteTicks = 0;
      _lastReroute = null;
    });
    _mapController.move(me, 17);
    _trackNavigation();
  }

  /// Back to the overview; [done] (after arriving) closes directions too.
  void _stopNavigation({bool done = false}) {
    setState(() {
      _navigating = false;
      _navArrived = false;
    });
    if (done) {
      _endDirections();
    } else if (_mode == TripMode.transit) {
      _showTransitOption();
    } else if (_routes[_mode.road] case final route?) {
      _fitRoute(route);
    }
  }

  void _recenter() {
    setState(() => _followUser = true);
    if (_userLocation case final me?) _mapController.move(me, 17);
  }

  /// On every new position: follow, move through the steps, notice
  /// arriving and leaving the route.
  void _trackNavigation() {
    final me = _userLocation;
    if (me == null) return;
    if (_followUser) {
      final zoom = _mapController.camera.zoom;
      _mapController.move(me, zoom < 15 ? 17 : zoom);
    }

    if (_mode == TripMode.transit) {
      final legs = _transitOption?.legs;
      if (legs == null || legs.isEmpty) return;
      var leg = _navLeg;
      while (leg < legs.length - 1 && _distance(me, legs[leg].to) < 40) {
        leg++;
      }
      final arrived =
          leg == legs.length - 1 && _distance(me, legs.last.to) < 40;
      if (leg != _navLeg || (arrived && !_navArrived)) {
        setState(() {
          _navLeg = leg;
          _navArrived = _navArrived || arrived;
        });
      }
      return;
    }

    final road = _mode.road;
    final route = road == null ? null : _routes[road];
    if (route == null) return;
    final progress = RouteProgress.of(route, me);
    if (progress.arrived && !_navArrived) setState(() => _navArrived = true);
    _offRouteTicks = progress.offRoute ? _offRouteTicks + 1 : 0;
    final last = _lastReroute;
    // Two fixes in a row, so one GPS jump doesn't redraw the route. Only
    // when the trip starts here; otherwise the user chose another start.
    if (_offRouteTicks >= 2 &&
        !_navArrived &&
        _routeFrom.isMyLocation &&
        (last == null ||
            DateTime.now().difference(last) > const Duration(seconds: 15))) {
      _reroute(me, road!, route.points.last);
    }
  }

  Future<void> _reroute(LatLng me, TravelMode road, LatLng to) async {
    _lastReroute = DateTime.now();
    final request = _routeRequest;
    try {
      final route = await widget.routingService.route(me, to, road);
      if (!mounted || request != _routeRequest || !_navigating) return;
      setState(() {
        _routes[road] = route;
        _offRouteTicks = 0;
      });
    } catch (_) {
      // Keep the old route; the next fixes retry.
    }
  }

  void _stepTransit(int by) {
    final legs = _transitOption?.legs;
    if (legs == null) return;
    final next = _navLeg + by;
    setState(() {
      if (next >= legs.length) {
        _navArrived = true;
      } else {
        _navLeg = next.clamp(0, legs.length - 1);
        _navArrived = false;
      }
    });
    if (!_followUser) {
      final leg = legs[_navLeg];
      _mapController.fitCamera(
        CameraFit.coordinates(
          coordinates: [leg.from, ...leg.path, leg.to],
          padding: const EdgeInsets.fromLTRB(48, 160, 48, 300),
          maxZoom: 17,
        ),
      );
    }
  }

  /// Time left on a transit trip: what's left of this step, then the rest.
  Duration _transitRemaining(TransitOption option, LatLng? me) {
    var minutes = 0.0;
    for (var i = _navLeg; i < option.legs.length; i++) {
      final leg = option.legs[i];
      var share = 1.0;
      if (i == _navLeg && me != null) {
        final whole = _distance(leg.from, leg.to);
        if (whole > 0) share = (_distance(me, leg.to) / whole).clamp(0.0, 1.0);
      }
      minutes += leg.minutes * share + leg.waitMinutes;
    }
    return Duration(seconds: (minutes * 60).round());
  }

  Widget _navigationBanner() {
    final me = _userLocation;
    if (_mode == TripMode.transit) {
      final option = _transitOption;
      if (option == null || option.legs.isEmpty) {
        return const NavigationBanner(icon: Icons.directions_bus, title: '…');
      }
      if (_navArrived) {
        return const NavigationBanner(icon: Icons.flag, title: 'وصلت لوجهتك');
      }
      final leg = option.legs[_navLeg.clamp(0, option.legs.length - 1)];
      final last = identical(leg, option.legs.last);
      final distance = me == null ? null : _distance(me, leg.to).toDouble();
      switch (leg.type) {
        case LegType.walk:
          return NavigationBanner(
            icon: Icons.directions_walk,
            title: last ? 'امشِ لوجهتك' : 'امشِ لموقف ${leg.toLabel}',
            distanceMeters: distance,
          );
        case LegType.taxi:
          return NavigationBanner(
            icon: Icons.local_taxi,
            title: last ? 'خود تكسي لوجهتك' : 'خود تكسي لـ${leg.toLabel}',
            distanceMeters: distance,
          );
        case LegType.ride:
          final line = leg.line!;
          return NavigationBanner(
            icon: line.type.icon,
            leading: LineBadge(line: line, size: 44),
            title: 'اركب ${line.type.label} ${line.name}',
            subtitle: [
              'انزل بـ${leg.toLabel}',
              '${leg.stops} ${leg.stops == 1 ? 'موقف' : 'مواقف'}',
              if (distance != null) 'باقي ${formatDistance(distance)}',
            ].join(' · '),
          );
      }
    }
    final route = _routes[_mode.road];
    if (route == null || me == null) {
      return const NavigationBanner(
        icon: Icons.navigation,
        title: 'عم نحدد موقعك…',
      );
    }
    final progress = RouteProgress.of(route, me);
    if (_navArrived || progress.arrived) {
      return const NavigationBanner(icon: Icons.flag, title: 'وصلت لوجهتك');
    }
    final next = progress.next;
    return NavigationBanner(
      icon: next?.icon ?? Icons.straight,
      title: next?.instruction ?? 'كمّل عالمسار',
      distanceMeters: progress.toNext,
    );
  }

  Widget _navigationPanel(ThemeData theme) {
    final me = _userLocation;
    if (_mode == TripMode.transit) {
      final option = _transitOption;
      final legs = option?.legs ?? const <PlanLeg>[];
      return NavigationPanel(
        remaining: option == null
            ? Duration.zero
            : _transitRemaining(option, me),
        arrived: _navArrived,
        onEnd: () => _stopNavigation(done: _navArrived),
        steps: _navArrived || legs.isEmpty
            ? null
            : Row(
                children: [
                  IconButton.outlined(
                    tooltip: 'الخطوة السابقة',
                    icon: const Icon(Icons.chevron_right),
                    onPressed: _navLeg > 0 ? () => _stepTransit(-1) : null,
                  ),
                  Expanded(
                    child: Text(
                      'الخطوة ${_navLeg + 1} من ${legs.length}',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
                  IconButton.outlined(
                    tooltip: 'الخطوة التالية',
                    icon: const Icon(Icons.chevron_left),
                    onPressed: () => _stepTransit(1),
                  ),
                ],
              ),
      );
    }
    final route = _routes[_mode.road];
    final progress = route == null || me == null
        ? null
        : RouteProgress.of(route, me);
    final arrived = _navArrived || (progress?.arrived ?? false);
    return NavigationPanel(
      remaining: progress?.remainingTime ?? route?.duration ?? Duration.zero,
      remainingMeters: progress?.remainingMeters ?? route?.distanceMeters,
      arrived: arrived,
      notice: progress == null || !progress.offRoute || arrived
          ? null
          : _routeFrom.isMyLocation
          ? 'طلعت عن المسار، عم نحسبلك طريق جديد…'
          : 'إنت بعيد عن المسار.',
      onEnd: () => _stopNavigation(done: arrived),
    );
  }

  void _closeResults() {
    _searchFocus.unfocus();
    setState(() => _resultsOpen = false);
  }

  Future<void> _submitSearch() async {
    await _refresh();
    if (!mounted || _places.isEmpty) return;
    final points = _places.map((p) => p.location).toList();
    if (points.length == 1) {
      _mapController.move(points.single, 14);
    } else {
      _mapController.fitCamera(
        CameraFit.coordinates(
          coordinates: points,
          padding: const EdgeInsets.fromLTRB(48, 220, 48, 48),
          maxZoom: 15,
        ),
      );
    }
  }

  LatLng? get _userLocation => _position == null
      ? null
      : LatLng(_position!.latitude, _position!.longitude);

  @override
  void initState() {
    super.initState();
    _searchFocus.addListener(() => setState(() {}));
    widget.rides.addListener(_onRideChanged);
    _refresh();
  }

  RideStatus? _lastRideStatus;

  // The road the taxi takes to the rider (or, on the trip, to the drop-off).
  List<LatLng>? _carRoute;
  RideStatus? _carRouteFor;
  DateTime _carRoutedAt = DateTime.fromMillisecondsSinceEpoch(0);
  bool _carRouting = false;

  Future<void> _updateCarRoute(Ride? ride) async {
    final car = ride?.driver?.location;
    final status = ride?.status;
    final drawn =
        status == RideStatus.accepted || status == RideStatus.inProgress;
    if (ride == null || car == null || !drawn) {
      _carRoute = null;
      _carRouteFor = null;
      return;
    }
    final route = _carRoute;
    final stale =
        route == null ||
        _carRouteFor != status ||
        distanceFromRoute(route, car) > 80;
    if (!stale ||
        _carRouting ||
        (_carRouteFor == status &&
            DateTime.now().difference(_carRoutedAt) <
                const Duration(seconds: 15))) {
      return;
    }
    _carRouting = true;
    _carRoutedAt = DateTime.now();
    final target = status == RideStatus.inProgress
        ? ride.dropoff.location
        : ride.pickup.location;
    try {
      final result = await widget.routingService.route(
        car,
        target,
        TravelMode.driving,
      );
      if (!mounted || widget.rides.ride?.status != status) return;
      setState(() {
        _carRoute = result.points;
        _carRouteFor = status;
      });
    } catch (_) {
      // No route: the car marker alone still shows where it is.
    } finally {
      _carRouting = false;
    }
  }

  void _onRideChanged() {
    if (!mounted) return;
    final ride = widget.rides.ride;
    unawaited(_updateCarRoute(ride));
    // Frame the driver and the pickup when a driver accepts.
    if (ride?.status == RideStatus.accepted &&
        _lastRideStatus != RideStatus.accepted) {
      final driverAt = ride!.driver?.location;
      if (driverAt != null) {
        _mapController.fitCamera(
          CameraFit.coordinates(
            coordinates: [driverAt, ride.pickup.location],
            padding: const EdgeInsets.fromLTRB(64, 160, 64, 280),
            maxZoom: 16,
          ),
        );
      }
    }
    _lastRideStatus = ride?.status;
    setState(() {});
    if (widget.rides.takeNotice() case final notice?) {
      _toast(notice);
    }
  }

  void _toast(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _orderTaxi(Place place) =>
      _orderTaxiBetween(const Endpoint.myLocation(), Endpoint.place(place));

  Future<void> _orderTaxiBetween(Endpoint from, Endpoint to) async {
    _closeResults();
    if (!widget.auth.isSignedIn) {
      final signedIn = await Navigator.push<bool>(
        context,
        MaterialPageRoute(builder: (_) => AuthScreen(auth: widget.auth)),
      );
      if (signedIn != true || !mounted) return;
    }
    if (widget.rides.hasActiveRide) {
      _toast('عندك رحلة جارية.');
      return;
    }
    if (from == to) {
      _toast('نقطة الانطلاق والوجهة نفس المكان.');
      return;
    }

    LatLng? me;
    if (from.isMyLocation || to.isMyLocation) {
      final messenger = ScaffoldMessenger.of(context);
      if (_userLocation == null) _toast('عم نحدد موقعك…');
      try {
        me = await _ensureLocation();
      } on LocationUnavailable catch (e) {
        messenger.hideCurrentSnackBar();
        if (mounted) _toast('${e.message} لازم نعرف وين نبعتلك التكسي.');
        return;
      }
      messenger.hideCurrentSnackBar();
      if (me == null || !mounted) return;
    }
    final pickup = RidePoint(from.place?.location ?? me!, from.label);
    final dropoff = RidePoint(to.place?.location ?? me!, to.label);

    final ordered = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => TaxiRequestSheet(
        rides: widget.rides,
        pickup: pickup,
        dropoff: dropoff,
      ),
    );
    if (ordered == true && mounted) {
      _endDirections();
      _mapController.move(pickup.location, 16);
    }
  }

  void _openDriverMode() {
    Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => DriverScreen(
          api: widget.rides.api,
          locationService: widget.locationService,
          routingService: widget.routingService,
          showTiles: widget.showTiles,
        ),
      ),
    );
  }

  void _openStop(TransitStop stop) {
    _closeResults();
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => StopSheet(
        api: widget.transitApi,
        stop: stop,
        refreshEvery: widget.transitRefresh == null
            ? null
            : const Duration(seconds: 15),
      ),
    );
  }

  void _openIntercity() {
    Navigator.push<int>(
      context,
      MaterialPageRoute(
        builder: (_) => IntercityScreen(api: widget.transitApi),
      ),
    );
  }

  void _openTracker() {
    Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => TrackerScreen(
          api: widget.transitApi,
          locationService: widget.locationService,
        ),
      ),
    );
  }

  @override
  void dispose() {
    _liveTimer?.cancel();
    widget.rides.removeListener(_onRideChanged);
    _positionSub?.cancel();
    _debounce?.cancel();
    _searchController.dispose();
    _searchFocus.dispose();
    _mapController.dispose();
    super.dispose();
  }

  /// Waits for the user to pause typing so live search isn't hit per keystroke.
  void _onQueryChanged(String _) {
    _debounce?.cancel();
    setState(() {
      _searching = _searchController.text.trim().isNotEmpty;
      _resultsOpen = _searchController.text.isNotEmpty;
    });
    _debounce = Timer(const Duration(milliseconds: 600), _refresh);
  }

  Future<void> _refresh() async {
    _debounce?.cancel();
    final query = _searchController.text;
    final category = _category;
    List<Place>? places;
    var failed = false;
    try {
      places = await widget.repository.search(query: query, category: category);
    } catch (_) {
      failed = true;
    }
    // Drop stale results if the filters changed while awaiting.
    if (!mounted || query != _searchController.text || category != _category) {
      return;
    }
    setState(() {
      _searching = false;
      _searchFailed = failed;
      if (places != null) _places = places;
      if (failed) _places = const [];
    });
  }

  void _selectCategory(PlaceCategory? category) {
    setState(() => _category = category);
    _refresh();
  }

  void _openPlace(Place place) {
    _closeResults();
    _mapController.move(place.location, 16);
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.55,
        minChildSize: 0.3,
        maxChildSize: 0.92,
        builder: (_, scrollController) => PlaceDetailsSheet(
          place: place,
          userLocation: _userLocation,
          detailsService: widget.detailsService,
          reviewsRepository: widget.reviewsRepository,
          scrollController: scrollController,
          onDirections: () => _startDirections(place),
          onTaxi: () => _orderTaxi(place),
        ),
      ),
    );
  }

  Future<void> _locateMe() async {
    if (_userLocation != null) {
      _mapController.move(_userLocation!, 16);
      return;
    }
    setState(() => _locating = true);
    try {
      await widget.locationService.ensureAccess();
      _positionSub ??= widget.locationService.positions().listen(
        (p) {
          final first = _position == null;
          setState(() => _locating = false);
          _onPosition(p);
          if (first && !_navigating) _mapController.move(_userLocation!, 16);
        },
        onError: (Object _) {
          if (!mounted || _position != null) return;
          setState(() => _locating = false);
          _toast('تعذّر تحديد موقعك الحالي.');
        },
      );
    } on LocationUnavailable catch (e) {
      if (!mounted) return;
      setState(() => _locating = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  /// Short time (or price) under each tab of the directions panel.
  Map<TripMode, String?> _modeTimes() {
    String? road(TravelMode m) {
      final r = _routes[m];
      if (r != null) return formatDuration(r.duration);
      return _routing ? null : '—';
    }

    final transit = _transit;
    return {
      TripMode.driving: road(TravelMode.driving),
      TripMode.walking: road(TravelMode.walking),
      TripMode.transit: transit == null
          ? (_transitError != null || _routeError != null ? '—' : null)
          : transit.isEmpty
          ? '—'
          : formatDuration(Duration(minutes: transit.first.totalMinutes)),
      TripMode.taxi: _quote != null
          ? formatFare(_quote!.fare, _quote!.currency)
          : road(TravelMode.driving),
    };
  }

  Widget _routeBody(ThemeData theme) {
    switch (_mode) {
      case TripMode.transit:
        return TransitPlanView(
          options: _transit,
          loading: _transit == null && _transitError == null,
          error: _transitError ?? (_transit == null ? _routeError : null),
          selected: _transitIndex,
          onSelect: _selectTransitOption,
          onStopTap: _openBoardingStop,
          onIntercity: _openIntercity,
        );
      case TripMode.taxi:
        final route = _routes[TravelMode.driving];
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _RoadSummary(route: route, loading: _routing, error: _routeError),
            const SizedBox(height: 4),
            Text(
              _quote != null
                  ? 'السعر المتوقع ${formatFare(_quote!.fare, _quote!.currency)} · ثابت من الطلب'
                  : widget.auth.isSignedIn
                  ? 'بنحسبلك السعر قبل ما تطلب.'
                  : 'سجّل دخولك لتطلب تكسي وتشوف السعر.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              icon: const Icon(Icons.local_taxi),
              label: const Text('اطلب تكسي'),
              onPressed: () => _orderTaxiBetween(_routeFrom, _routeTo),
            ),
          ],
        );
      case TripMode.driving:
      case TripMode.walking:
        return _RoadSummary(
          route: _routes[_mode.road],
          loading: _routing,
          error: _routeError,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final showResults = _resultsOpen && _searchController.text.isNotEmpty;
    final ride = widget.rides.ride;
    final rideLive = ride != null && ride.status.isActive;

    return Scaffold(
      body: Stack(
        children: [
          FlutterMap(
            mapController: _mapController,
            options: MapOptions(
              initialCenter: damascusCenter,
              initialZoom: 14,
              onTap: (_, _) => _closeResults(),
              // Panning while navigating stops following, until "رجوع".
              onPositionChanged: (_, hasGesture) {
                if (hasGesture && _navigating && _followUser) {
                  setState(() => _followUser = false);
                }
              },
            ),
            children: [
              if (widget.showTiles) ...[
                if (_style.usesImagery)
                  TileLayer(
                    key: const ValueKey('imagery'),
                    urlTemplate: esriImageryUrl,
                    userAgentPackageName: 'com.teryaq.teryaq_app',
                    maxNativeZoom: 18,
                  )
                else
                  TileLayer(
                    key: const ValueKey('streets'),
                    urlTemplate: standardTilesUrl,
                    userAgentPackageName: 'com.teryaq.teryaq_app',
                  ),
                if (_style == MapStyle.hybrid)
                  TileLayer(
                    key: const ValueKey('labels'),
                    urlTemplate: esriLabelsUrl,
                    userAgentPackageName: 'com.teryaq.teryaq_app',
                    maxNativeZoom: 18,
                  ),
              ],
              if (_directionsOpen && _mode == TripMode.transit)
                if (_transitOption case final option?) ...[
                  PolylineLayer(
                    polylines: [
                      for (final leg in option.legs)
                        if (leg.type == LegType.ride)
                          Polyline(
                            points: leg.path,
                            strokeWidth: 6,
                            color: leg.line!.color,
                            borderStrokeWidth: 1.5,
                            borderColor: Colors.white,
                          )
                        else
                          Polyline(
                            points: [leg.from, leg.to],
                            strokeWidth: 4,
                            color: leg.type == LegType.walk
                                ? Colors.blueGrey
                                : Colors.amber.shade700,
                            pattern: StrokePattern.dotted(),
                          ),
                    ],
                  ),
                  MarkerLayer(
                    markers: [
                      for (final leg in option.rides) ...[
                        Marker(
                          point: leg.from,
                          width: 28,
                          height: 28,
                          child: GestureDetector(
                            onTap: () => _openBoardingStop(leg),
                            child: StopMarker(color: leg.line!.color),
                          ),
                        ),
                        Marker(
                          point: leg.to,
                          width: 22,
                          height: 22,
                          child: StopMarker(color: leg.line!.color),
                        ),
                        for (final v
                            in _liveVehicles[leg.line!.id] ??
                                const <LiveVehicle>[])
                          Marker(
                            point: v.location,
                            width: 32,
                            height: 32,
                            child: Tooltip(
                              message: v.plate,
                              child: VehicleMarker(line: leg.line!),
                            ),
                          ),
                      ],
                    ],
                  ),
                ],
              if (_mode.road case final road? when _directionsOpen)
                if (_routes[road] case final route?)
                  PolylineLayer(
                    polylines: [
                      Polyline(
                        points: route.points,
                        strokeWidth: 6,
                        color: theme.colorScheme.primary,
                        borderStrokeWidth: 2,
                        borderColor: theme.colorScheme.onPrimary,
                        pattern: route.mode == TravelMode.walking
                            ? StrokePattern.dotted()
                            : const StrokePattern.solid(),
                      ),
                    ],
                  ),
              if (rideLive && ride.driver?.location != null)
                if (_carRoute case final route?)
                  PolylineLayer(
                    polylines: [
                      Polyline(
                        points: remainingRoute(route, ride.driver!.location!),
                        strokeWidth: 6,
                        color: Colors.amber.shade700,
                        borderStrokeWidth: 2,
                        borderColor: Colors.white,
                      ),
                    ],
                  ),
              MarkerLayer(
                markers: [
                  if (rideLive) ...[
                    if (ride.status != RideStatus.inProgress)
                      Marker(
                        point: ride.pickup.location,
                        width: 28,
                        height: 28,
                        child: const _PickupMarker(),
                      ),
                    Marker(
                      point: ride.dropoff.location,
                      width: 40,
                      height: 40,
                      child: const Icon(
                        Icons.flag_circle,
                        size: 40,
                        color: Colors.redAccent,
                      ),
                    ),
                  ],
                  if (_directionsOpen && _routeFrom.place != null)
                    Marker(
                      point: _routeFrom.place!.location,
                      width: 24,
                      height: 24,
                      child: const _PickupMarker(),
                    ),
                  // The destination may not be among the current results.
                  if (_routeTarget case final target?
                      when !_places.contains(target))
                    Marker(
                      point: target.location,
                      width: 40,
                      height: 40,
                      child: _PlaceMarker(category: target.category),
                    ),
                  for (final place in _places)
                    Marker(
                      point: place.location,
                      width: 40,
                      height: 40,
                      child: GestureDetector(
                        onTap: () => _openPlace(place),
                        child: _PlaceMarker(category: place.category),
                      ),
                    ),
                  if (_userLocation != null)
                    Marker(
                      point: _userLocation!,
                      width: 22,
                      height: 22,
                      child: const _UserMarker(),
                    ),
                  if (rideLive && ride.driver?.location != null)
                    Marker(
                      point: ride.driver!.location!,
                      width: 40,
                      height: 40,
                      child: const _CarMarker(),
                    ),
                ],
              ),
              RichAttributionWidget(
                attributions: [
                  for (final a in _style.attributions) TextSourceAttribution(a),
                ],
              ),
            ],
          ),
          // Pin to the screen width; unpositioned Stack children get loose
          // constraints and the SearchBar would overflow on narrow screens.
          PositionedDirectional(
            top: 0,
            start: 0,
            end: 0,
            child: SafeArea(
              child: _navigating && ride == null
                  ? Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                      child: _navigationBanner(),
                    )
                  : Column(
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                          child: SearchBar(
                            constraints: const BoxConstraints(minHeight: 56),
                            controller: _searchController,
                            focusNode: _searchFocus,
                            hintText: 'ابحث عن مكان في سوريا',
                            leading: const Icon(Icons.search),
                            trailing: [
                              if (_searchController.text.isNotEmpty)
                                IconButton(
                                  tooltip: 'مسح',
                                  icon: const Icon(Icons.close),
                                  onPressed: () {
                                    _searchController.clear();
                                    setState(() => _resultsOpen = false);
                                    _refresh();
                                  },
                                ),
                              if (_searchController.text.isEmpty)
                                IconButton(
                                  tooltip: 'الاتجاهات',
                                  icon: const Icon(Icons.directions_outlined),
                                  onPressed: _openPlanner,
                                ),
                              AccountButton(
                                auth: widget.auth,
                                onDriverMode: _openDriverMode,
                                onVehicleTracker: _openTracker,
                              ),
                            ],
                            onTap: () => setState(() => _resultsOpen = true),
                            onChanged: _onQueryChanged,
                            onSubmitted: (_) => _submitSearch(),
                          ),
                        ),
                        if (showResults)
                          _SearchResults(
                            places: _places,
                            loading: _searching,
                            failed: _searchFailed,
                            onTap: _openPlace,
                          )
                        else
                          CategoryChips(
                            selected: _category,
                            onSelected: _selectCategory,
                          ),
                      ],
                    ),
            ),
          ),
          if (_position != null && _position!.speed >= 0)
            PositionedDirectional(
              bottom: 32,
              end: 16,
              child: SafeArea(child: _SpeedBadge(position: _position!)),
            ),
        ],
      ),
      bottomSheet: ride != null
          ? RidePanel(
              key: ValueKey('ride-${ride.id}'),
              rides: widget.rides,
              ride: ride,
            )
          : !_directionsOpen
          ? null
          : _navigating
          ? _navigationPanel(theme)
          : RoutePanel(
              from: _routeFrom,
              to: _routeTo,
              mode: _mode,
              times: _modeTimes(),
              body: _routeBody(theme),
              onModeChanged: _selectMode,
              onEditFrom: () => _editRouteEnd(origin: true),
              onEditTo: () => _editRouteEnd(origin: false),
              onSwap: _swapRouteEnds,
              onClose: _endDirections,
              onStart: _canStart ? _startNavigation : null,
            ),
      // The trip panel has its own controls; the buttons would cover them.
      floatingActionButton: _navigating && ride == null
          ? (_followUser
                ? null
                : FloatingActionButton.extended(
                    heroTag: 'recenter',
                    icon: const Icon(Icons.navigation),
                    label: const Text('رجوع لموقعي'),
                    onPressed: _recenter,
                  ))
          : _directionsOpen && ride == null
          ? null
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                FloatingActionButton.small(
                  heroTag: 'map-style',
                  tooltip: 'نوع الخريطة',
                  onPressed: _chooseStyle,
                  child: Icon(_style.icon),
                ),
                const SizedBox(height: 12),
                FloatingActionButton(
                  heroTag: 'locate',
                  tooltip: 'موقعي',
                  onPressed: _locating ? null : _locateMe,
                  child: _locating
                      ? SizedBox.square(
                          dimension: 24,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.5,
                            color: theme.colorScheme.onPrimaryContainer,
                          ),
                        )
                      : const Icon(Icons.my_location),
                ),
              ],
            ),
    );
  }
}

class _SearchResults extends StatelessWidget {
  const _SearchResults({
    required this.places,
    required this.loading,
    required this.failed,
    required this.onTap,
  });

  final List<Place> places;
  final bool loading;
  final bool failed;
  final ValueChanged<Place> onTap;

  @override
  Widget build(BuildContext context) {
    final Widget body;
    if (places.isEmpty && loading) {
      body = const ListTile(
        leading: SizedBox.square(
          dimension: 20,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
        title: Text('جارٍ البحث…'),
      );
    } else if (places.isEmpty) {
      body = ListTile(
        leading: Icon(failed ? Icons.wifi_off : Icons.search_off),
        title: Text(failed ? 'تعذّر الاتصال بخدمة البحث' : 'لا توجد نتائج'),
      );
    } else {
      body = _list();
    }
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (loading && places.isNotEmpty)
            const LinearProgressIndicator(minHeight: 2),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 320),
            child: body,
          ),
        ],
      ),
    );
  }

  Widget _list() {
    return ListView.builder(
      shrinkWrap: true,
      padding: EdgeInsets.zero,
      itemCount: places.length,
      itemBuilder: (context, i) {
        final place = places[i];
        return ListTile(
          leading: Icon(place.category.icon),
          title: Text(place.name),
          subtitle: Text(
            place.address ?? place.category.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          onTap: () => onTap(place),
        );
      },
    );
  }
}

class _PlaceMarker extends StatelessWidget {
  const _PlaceMarker({required this.category});

  final PlaceCategory category;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.primary,
        shape: BoxShape.circle,
        border: Border.all(color: scheme.onPrimary, width: 2),
        boxShadow: const [BoxShadow(blurRadius: 4, color: Colors.black26)],
      ),
      child: Icon(category.icon, size: 20, color: scheme.onPrimary),
    );
  }
}

/// Time and distance of a car or walking route.
class _RoadSummary extends StatelessWidget {
  const _RoadSummary({
    required this.route,
    required this.loading,
    required this.error,
  });

  final RouteResult? route;
  final bool loading;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final route = this.route;
    if (route == null && loading) {
      return const Row(
        children: [
          SizedBox.square(
            dimension: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          SizedBox(width: 12),
          Text('جارٍ حساب المسار…'),
        ],
      );
    }
    if (route == null) {
      return Text(
        error ?? 'لا يوجد مسار.',
        style: TextStyle(color: theme.colorScheme.error),
      );
    }
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: formatDuration(route.duration),
            style: theme.textTheme.headlineSmall?.copyWith(
              color: theme.colorScheme.primary,
              fontWeight: FontWeight.bold,
            ),
          ),
          TextSpan(
            text: '  ·  ${formatDistance(route.distanceMeters)}',
            style: theme.textTheme.titleMedium,
          ),
        ],
      ),
    );
  }
}

class _PickupMarker extends StatelessWidget {
  const _PickupMarker();

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.green.shade600,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 4),
        boxShadow: const [BoxShadow(blurRadius: 6, color: Colors.black38)],
      ),
    );
  }
}

class _CarMarker extends StatelessWidget {
  const _CarMarker();

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.amber.shade600,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 2),
        boxShadow: const [BoxShadow(blurRadius: 6, color: Colors.black38)],
      ),
      child: const Icon(Icons.local_taxi, size: 22, color: Colors.black87),
    );
  }
}

class _UserMarker extends StatelessWidget {
  const _UserMarker();

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.blue,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 3),
        boxShadow: const [BoxShadow(blurRadius: 6, color: Colors.black38)],
      ),
    );
  }
}

class _SpeedBadge extends StatelessWidget {
  const _SpeedBadge({required this.position});

  final Position position;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final kmh = (position.speed * 3.6).round();
    return Material(
      elevation: 3,
      shape: const CircleBorder(),
      color: theme.colorScheme.surface,
      child: SizedBox.square(
        dimension: 64,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text('$kmh', style: theme.textTheme.titleLarge),
            Text('كم/س', style: theme.textTheme.labelSmall),
          ],
        ),
      ),
    );
  }
}
