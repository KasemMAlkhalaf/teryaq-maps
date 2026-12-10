import 'dart:async';

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/api_client.dart';
import '../../maps/data/location_service.dart';
import '../data/transit_api.dart';
import '../models/transit.dart';
import 'transit_widgets.dart';

/// The bus/microbus driver's phone becomes the vehicle's GPS tracker.
/// The code comes from the admin panel (المركبات ← رمز التتبع).
class TrackerScreen extends StatefulWidget {
  const TrackerScreen({
    super.key,
    required this.api,
    this.locationService = const LocationService(),
    this.sendEvery = const Duration(seconds: 10),
  });

  final TransitApi api;
  final LocationService locationService;
  final Duration sendEvery;

  @override
  State<TrackerScreen> createState() => _TrackerScreenState();
}

class _TrackerScreenState extends State<TrackerScreen> {
  final _code = TextEditingController();
  TrackedVehicle? _vehicle;
  String? _error;
  bool _checking = false;

  bool _sending = false;
  StreamSubscription<dynamic>? _positions;
  Timer? _timer;
  LatLng? _fix;
  double? _speedKmh;
  DateTime? _lastSent;
  int _sent = 0;

  @override
  void dispose() {
    _stop();
    _code.dispose();
    super.dispose();
  }

  Future<void> _check() async {
    setState(() {
      _checking = true;
      _error = null;
    });
    try {
      final vehicle = await widget.api.tracker(_code.text);
      if (mounted) setState(() => _vehicle = vehicle);
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = e is ApiException
              ? e.message
              : 'صار خطأ. جرّب مرة تانية.',
        );
      }
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _start() async {
    try {
      await widget.locationService.ensureAccess();
    } on LocationUnavailable catch (e) {
      setState(() => _error = e.message);
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    _positions = widget.locationService.positions().listen((p) {
      _fix = LatLng(p.latitude, p.longitude);
      _speedKmh = p.speed >= 0 ? p.speed * 3.6 : null;
    }, onError: (Object _) {});
    _timer = Timer.periodic(widget.sendEvery, (_) => _send());
    final first = await widget.locationService.current();
    _fix = LatLng(first.latitude, first.longitude);
    await _send();
  }

  Future<void> _send() async {
    final fix = _fix;
    if (fix == null || !_sending) return;
    try {
      await widget.api.sendTrackerLocation(
        _code.text,
        fix,
        speedKmh: _speedKmh,
      );
      if (mounted) {
        setState(() {
          _lastSent = DateTime.now();
          _sent++;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = e is ApiException
              ? e.message
              : 'ما وصل الموقع، رح نعيد المحاولة.',
        );
      }
    }
  }

  void _stop() {
    _positions?.cancel();
    _positions = null;
    _timer?.cancel();
    _timer = null;
    _sending = false;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final vehicle = _vehicle;

    return Scaffold(
      appBar: AppBar(title: const Text('تتبع مركبة')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          if (vehicle == null) ...[
            const Text(
              'هالشاشة لسائقي الباصات والسرافيس: بتخلي موبايلك يبعت موقع المركبة '
              'للركاب. اكتب رمز التتبع اللي أعطتك ياه إدارة ترياق.',
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _code,
              textDirection: TextDirection.ltr,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(
                labelText: 'رمز التتبع',
                hintText: 'ABCD-2345',
                border: OutlineInputBorder(),
              ),
              onSubmitted: (_) => _check(),
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: _checking ? null : _check,
              child: const Text('تأكيد'),
            ),
          ] else ...[
            Card(
              child: ListTile(
                leading: vehicle.line == null
                    ? const Icon(Icons.directions_bus)
                    : LineBadge(line: vehicle.line!),
                title: Text(vehicle.line?.name ?? 'بدون خط'),
                subtitle: Text(vehicle.plate),
              ),
            ),
            const SizedBox(height: 20),
            Icon(
              _sending ? Icons.sensors : Icons.sensors_off,
              size: 72,
              color: _sending
                  ? theme.colorScheme.primary
                  : theme.colorScheme.outline,
            ),
            const SizedBox(height: 8),
            Text(
              _sending
                  ? (_lastSent == null
                        ? 'عم نحدد الموقع…'
                        : 'عم نبعت الموقع · آخر إرسال ${_lastSent!.hour.toString().padLeft(2, '0')}:${_lastSent!.minute.toString().padLeft(2, '0')}:${_lastSent!.second.toString().padLeft(2, '0')} · $_sent مرة')
                  : 'الإرسال متوقف',
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              'خلّي هالشاشة مفتوحة والموبايل عالشاحن طول الدوام.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 20),
            _sending
                ? OutlinedButton.icon(
                    icon: const Icon(Icons.stop),
                    label: const Text('إيقاف الإرسال'),
                    onPressed: () => setState(_stop),
                  )
                : FilledButton.icon(
                    icon: const Icon(Icons.play_arrow),
                    label: const Text('بدء الإرسال'),
                    onPressed: _start,
                  ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
          ],
        ],
      ),
    );
  }
}
