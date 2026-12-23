import 'dart:async';

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/api_client.dart';
import '../../../core/format.dart';
import '../../maps/data/location_service.dart';
import '../../maps/data/routing_service.dart';
import '../data/taxi_api.dart';
import '../models/ride.dart';
import 'chat_screen.dart';
import 'driver_nav_screen.dart';

/// Driver mode: apply with a vehicle, go online, take nearby requests and
/// move the ride through pickup, trip and drop-off.
class DriverScreen extends StatefulWidget {
  const DriverScreen({
    super.key,
    required this.api,
    this.locationService = const LocationService(),
    this.routingService,
    this.showTiles = true,
    this.pollInterval = const Duration(seconds: 5),
  });

  final TaxiApi api;
  final LocationService locationService;

  /// Directions inside the app; defaults to the public OSRM servers.
  final RoutingService? routingService;

  /// Off in tests (no network).
  final bool showTiles;

  /// Null turns polling off (tests).
  final Duration? pollInterval;

  @override
  State<DriverScreen> createState() => _DriverScreenState();
}

class _DriverScreenState extends State<DriverScreen> {
  bool _loading = true;
  String? _loadError;
  DriverProfile? _profile;

  bool _online = false;
  bool _switching = false;
  Ride? _current;
  List<Ride> _requests = const [];
  bool _busy = false;

  LatLng? _fix;
  DateTime _lastSent = DateTime.fromMillisecondsSinceEpoch(0);
  StreamSubscription<dynamic>? _positions;
  Timer? _poll;

  TaxiApi get _api => widget.api;

  /// Used when the device gives no location (testing on a PC or without GPS).
  static const _testLocation = LatLng(33.5138, 36.2765);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _stopTracking();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final profile = await _api.driverProfile();
      Ride? current;
      if (profile?.status == DriverStatus.approved) {
        current = await _api.driverCurrentRide();
      }
      if (!mounted) return;
      setState(() {
        _profile = profile;
        _current = current;
        _loading = false;
      });
      // Coming back to the screen mid-shift: keep receiving requests.
      if (profile?.status == DriverStatus.approved &&
          (profile!.isOnline || current != null)) {
        await _goOnline();
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadError = _message(e);
        });
      }
    }
  }

  static String _message(Object e) =>
      e is ApiException ? e.message : 'صار خطأ. حاول مرة تانية.';

  void _toast(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  // ---- Online / location ----------------------------------------------------

  Future<void> _goOnline() async {
    setState(() => _switching = true);
    try {
      LatLng at;
      try {
        await widget.locationService.ensureAccess();
        final p = await widget.locationService.current();
        at = LatLng(p.latitude, p.longitude);
      } on LocationUnavailable {
        // Testing without GPS: stand in central Damascus instead of blocking.
        at = _testLocation;
        if (mounted) {
          _toast('ما قدرنا نعرف موقعك، استخدمنا موقع تجريبي بوسط دمشق.');
        }
      }
      final profile = await _api.setOnline(true, at: at);
      if (!mounted) return;
      setState(() {
        _profile = profile;
        _online = true;
        _fix = at;
        _lastSent = DateTime.now();
      });
      _startTracking();
      await _tick();
    } catch (e) {
      if (mounted) _toast(_message(e));
    } finally {
      if (mounted) setState(() => _switching = false);
    }
  }

  Future<void> _goOffline() async {
    setState(() => _switching = true);
    _stopTracking();
    try {
      final profile = await _api.setOnline(false);
      if (mounted) {
        setState(() {
          _profile = profile;
          _online = false;
          _requests = const [];
        });
      }
    } catch (e) {
      if (mounted) _toast(_message(e));
    } finally {
      if (mounted) setState(() => _switching = false);
    }
  }

  void _startTracking() {
    _positions ??= widget.locationService.positions().listen((p) {
      _fix = LatLng(p.latitude, p.longitude);
      // Enough for the rider's map without draining the battery.
      if (DateTime.now().difference(_lastSent) > const Duration(seconds: 5)) {
        _lastSent = DateTime.now();
        _api.updateLocation(_fix!).ignore();
      }
      // GPS hiccup: the last fix keeps being re-sent by _tick.
    }, onError: (Object _) {});
    if (widget.pollInterval != null) {
      _poll ??= Timer.periodic(widget.pollInterval!, (_) => _tick());
    }
  }

  void _stopTracking() {
    _positions?.cancel();
    _positions = null;
    _poll?.cancel();
    _poll = null;
  }

  /// Refreshes the current ride, or the list of nearby requests.
  Future<void> _openChat(Ride ride) async {
    final rider = ride.rider;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => RideChatScreen(
          api: _api,
          rideId: ride.id,
          peerName: rider?.name ?? 'الراكب',
          peerIsDriver: false,
          peerPhone: rider?.phone,
          pollInterval: widget.pollInterval == null
              ? null
              : const Duration(seconds: 3),
        ),
      ),
    );
    // Clears the unread badge right away instead of on the next tick.
    if (mounted) await _tick();
  }

  Future<void> _tick() async {
    try {
      // Keep the server's position fresh even when standing still.
      if (_fix != null &&
          DateTime.now().difference(_lastSent) > const Duration(seconds: 30)) {
        _lastSent = DateTime.now();
        await _api.updateLocation(_fix!);
      }
      // A button press in flight decides the state; don't race it.
      if (_busy) return;
      final before = _current;
      if (before != null) {
        final current = await _api.driverCurrentRide();
        if (!mounted || _busy || !identical(_current, before)) return;
        // Riders can only cancel before the trip starts.
        if (current == null && before.status != RideStatus.inProgress) {
          _toast('الراكب لغى الرحلة.');
        }
        setState(() => _current = current);
      } else if (_online) {
        final requests = await _api.availableRides();
        if (!mounted || _busy || _current != null) return;
        setState(() => _requests = requests);
      }
    } catch (_) {
      // Network hiccup; next tick retries.
    }
  }

  // ---- Ride actions ---------------------------------------------------------

  Future<void> _accept(Ride ride) async {
    setState(() => _busy = true);
    try {
      final accepted = await _api.acceptRide(ride.id);
      if (mounted) {
        setState(() {
          _current = accepted;
          _requests = const [];
        });
      }
    } catch (e) {
      if (mounted) {
        _toast(_message(e));
        await _tick();
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _advance(DriverAction action) async {
    final ride = _current;
    if (ride == null) return;
    setState(() => _busy = true);
    try {
      final next = await _api.driverAction(ride.id, action);
      if (!mounted) return;
      setState(() => _current = next);
      if (action == DriverAction.complete) {
        _toast('خلصت الرحلة. استلم ${formatFare(ride.fare, ride.currency)}.');
        setState(() => _current = null);
        await _tick();
      } else if (action == DriverAction.release) {
        await _tick();
      }
    } catch (e) {
      if (mounted) _toast(_message(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _navigate(LatLng to, bool toPickup) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DriverNavScreen(
          routingService: widget.routingService ?? OsrmRoutingService(),
          locationService: widget.locationService,
          target: to,
          toPickup: toPickup,
          start: _fix,
          showTiles: widget.showTiles,
        ),
      ),
    );
  }

  // ---- UI -------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final Widget body;
    if (_loading) {
      body = const Center(child: CircularProgressIndicator());
    } else if (_loadError != null) {
      body = _Message(
        icon: Icons.wifi_off,
        text: _loadError!,
        action: TextButton(
          onPressed: _load,
          child: const Text('إعادة المحاولة'),
        ),
      );
    } else if (_profile == null) {
      body = _ApplyForm(
        api: _api,
        onApplied: (p) => setState(() => _profile = p),
      );
    } else if (_profile!.status == DriverStatus.pending) {
      body = _Message(
        icon: Icons.hourglass_top,
        text:
            'استلمنا طلبك لتصير سائق مع ترياق.\n'
            'فريقنا رح يتواصل معك ليتأكد من أوراقك (الهوية، الشهادة، أوراق '
            'السيارة)، وبعدها بتقدر تستقبل طلبات.',
        action: TextButton(onPressed: _load, child: const Text('تحديث')),
      );
    } else if (_profile!.status == DriverStatus.suspended) {
      body = const _Message(
        icon: Icons.block,
        text: 'حسابك كسائق موقوف حاليًا. تواصل مع ترياق.',
      );
    } else {
      body = _approved(context);
    }

    return Scaffold(
      appBar: AppBar(title: const Text('وضع السائق')),
      body: body,
    );
  }

  Widget _approved(BuildContext context) {
    final theme = Theme.of(context);
    final profile = _profile!;
    final current = _current;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: SwitchListTile(
            value: _online,
            onChanged: _switching || current != null
                ? null
                : (on) => on ? _goOnline() : _goOffline(),
            title: Text(_online ? 'عم تستقبل طلبات' : 'ما عم تستقبل طلبات'),
            subtitle: Text(
              '${profile.vehicle.description} · ${profile.vehicle.plate}'
              '${profile.rating.average == null ? '' : ' · ★ ${profile.rating.average!.toStringAsFixed(1)}'}',
            ),
            secondary: Icon(
              Icons.local_taxi,
              color: _online ? theme.colorScheme.primary : null,
            ),
          ),
        ),
        const SizedBox(height: 16),
        if (current != null)
          _CurrentRideCard(
            ride: current,
            busy: _busy,
            onAction: _advance,
            onNavigate: _navigate,
            onChat: () => _openChat(current),
          )
        else if (!_online)
          const _Message(
            icon: Icons.power_settings_new,
            text: 'شغّل الاستقبال لتشوف الطلبات القريبة منك.',
          )
        else if (_requests.isEmpty)
          const _Message(
            icon: Icons.radar,
            text: 'ما في طلبات قريبة هلأ.\nخلّي هالشاشة مفتوحة، والطلبات بتطلع هون لحالها.',
          )
        else ...[
          Text('طلبات قريبة', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          for (final ride in _requests)
            _RequestCard(
              ride: ride,
              busy: _busy,
              onAccept: () => _accept(ride),
            ),
        ],
      ],
    );
  }
}

class _RequestCard extends StatelessWidget {
  const _RequestCard({
    required this.ride,
    required this.busy,
    required this.onAccept,
  });

  final Ride ride;
  final bool busy;
  final VoidCallback onAccept;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    formatFare(ride.fare, ride.currency),
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: theme.colorScheme.primary,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                if (ride.distanceToPickupMeters case final d?)
                  Chip(
                    avatar: const Icon(Icons.near_me, size: 16),
                    label: Text('يبعد ${formatDistance(d)}'),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            _Leg(icon: Icons.trip_origin, text: ride.pickup.label),
            _Leg(icon: Icons.place, text: ride.dropoff.label),
            const SizedBox(height: 4),
            Text(
              'الرحلة ${formatDistance(ride.distanceMeters)} · '
              '${formatDuration(ride.duration)}',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: busy ? null : onAccept,
                child: const Text('قبول'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CurrentRideCard extends StatelessWidget {
  const _CurrentRideCard({
    required this.ride,
    required this.busy,
    required this.onAction,
    required this.onNavigate,
    required this.onChat,
  });

  final VoidCallback onChat;

  final Ride ride;
  final bool busy;
  final ValueChanged<DriverAction> onAction;
  final void Function(LatLng to, bool toPickup) onNavigate;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final rider = ride.rider;
    final toPickup = ride.status != RideStatus.inProgress;

    final (
      String title,
      String next,
      DriverAction action,
    ) = switch (ride.status) {
      RideStatus.accepted => (
        'روح لعند الراكب',
        'وصلت للراكب',
        DriverAction.arrived,
      ),
      RideStatus.arrived => (
        'الراكب عم يستناك',
        'بدء الرحلة',
        DriverAction.start,
      ),
      _ => ('بالطريق للوجهة', 'إنهاء الرحلة', DriverAction.complete),
    };

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              title,
              style: theme.textTheme.titleMedium?.copyWith(
                color: theme.colorScheme.primary,
                fontWeight: FontWeight.bold,
              ),
            ),
            if (rider != null)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: CircleAvatar(child: Text(rider.name.characters.first)),
                title: Text(rider.name),
                subtitle: Text(
                  formatFare(ride.fare, ride.currency),
                  style: theme.textTheme.bodyMedium,
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton.filledTonal(
                      tooltip: 'راسل الراكب',
                      icon: Badge(
                        isLabelVisible: ride.unreadMessages > 0,
                        label: Text('${ride.unreadMessages}'),
                        child: const Icon(Icons.chat_bubble_outline),
                      ),
                      onPressed: onChat,
                    ),
                    const SizedBox(width: 4),
                    IconButton.filledTonal(
                      tooltip: 'اتصل بالراكب',
                      icon: const Icon(Icons.call),
                      onPressed: () =>
                          launchUrl(Uri(scheme: 'tel', path: rider.phone)),
                    ),
                  ],
                ),
              ),
            _Leg(icon: Icons.trip_origin, text: ride.pickup.label),
            _Leg(icon: Icons.place, text: ride.dropoff.label),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              icon: const Icon(Icons.navigation_outlined),
              label: Text(toPickup ? 'الطريق للراكب' : 'الطريق للوجهة'),
              onPressed: () => onNavigate(
                toPickup ? ride.pickup.location : ride.dropoff.location,
                toPickup,
              ),
            ),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: busy ? null : () => onAction(action),
              child: Text(next),
            ),
            if (toPickup)
              TextButton(
                onPressed: busy ? null : () => onAction(DriverAction.release),
                child: const Text('ما بقدر آخدها'),
              ),
          ],
        ),
      ),
    );
  }
}

class _Leg extends StatelessWidget {
  const _Leg({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Icon(icon, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
        ],
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.icon, required this.text, this.action});

  final IconData icon;
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 48, color: Theme.of(context).colorScheme.outline),
          const SizedBox(height: 12),
          Text(text, textAlign: TextAlign.center),
          if (action != null) ...[const SizedBox(height: 8), action!],
        ],
      ),
    );
  }
}

class _ApplyForm extends StatefulWidget {
  const _ApplyForm({required this.api, required this.onApplied});

  final TaxiApi api;
  final ValueChanged<DriverProfile> onApplied;

  @override
  State<_ApplyForm> createState() => _ApplyFormState();
}

class _ApplyFormState extends State<_ApplyForm> {
  final _form = GlobalKey<FormState>();
  final _make = TextEditingController();
  final _model = TextEditingController();
  final _color = TextEditingController();
  final _plate = TextEditingController();
  final _company = TextEditingController();
  bool _sending = false;
  Map<String, String> _serverErrors = const {};
  String? _error;

  @override
  void dispose() {
    for (final c in [_make, _model, _color, _plate, _company]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() => _serverErrors = const {});
    if (!_form.currentState!.validate()) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final profile = await widget.api.applyAsDriver(
        make: _make.text.trim(),
        model: _model.text.trim(),
        color: _color.text.trim(),
        plate: _plate.text.trim(),
        company: _company.text.trim(),
      );
      widget.onApplied(profile);
    } on ApiException catch (e) {
      setState(() {
        _serverErrors = e.fieldErrors;
        _error = e.fieldErrors.isEmpty ? e.message : null;
      });
      _form.currentState!.validate();
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Widget _field(
    TextEditingController controller,
    String label,
    String serverKey, {
    String? hint,
    bool optional = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextFormField(
        controller: controller,
        decoration: InputDecoration(
          labelText: label,
          hintText: hint,
          border: const OutlineInputBorder(),
        ),
        textInputAction: TextInputAction.next,
        validator: (v) {
          if (_serverErrors[serverKey] case final e?) return e;
          if (!optional && (v == null || v.trim().isEmpty)) {
            return 'هالحقل مطلوب.';
          }
          return null;
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Form(
      key: _form,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('صير سائق مع ترياق', style: theme.textTheme.titleLarge),
          const SizedBox(height: 4),
          const Text(
            'عبّي معلومات سيارتك. بعد ما نتأكد من أوراقك بتقدر تستقبل طلبات.',
          ),
          const SizedBox(height: 16),
          _field(_make, 'نوع السيارة', 'vehicle_make', hint: 'كيا، هيونداي…'),
          _field(_model, 'الموديل', 'vehicle_model', hint: 'ريو، أفانتي…'),
          _field(_color, 'اللون', 'vehicle_color'),
          _field(_plate, 'رقم اللوحة', 'plate_number', hint: 'دمشق 123456'),
          _field(
            _company,
            'شركة التكسي (اختياري)',
            'company',
            hint: 'اتركه فاضي إذا شغلك مستقل',
            optional: true,
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                _error!,
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ),
          FilledButton(
            onPressed: _sending ? null : _submit,
            child: const Text('إرسال الطلب'),
          ),
        ],
      ),
    );
  }
}
