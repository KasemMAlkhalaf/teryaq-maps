import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../core/api_client.dart';
import '../../auth/data/auth_controller.dart';
import '../models/ride.dart';
import 'taxi_api.dart';

/// The rider's current taxi ride, kept fresh by polling the server.
///
/// Polling every few seconds is enough for a pilot; a WebSocket push can
/// replace [_poll] later without changing the UI.
class RideController extends ChangeNotifier {
  RideController({
    required this.api,
    required this.auth,
    this.pollInterval = const Duration(seconds: 4),
  }) {
    auth.addListener(_onAuthChanged);
    _onAuthChanged();
  }

  final TaxiApi api;
  final AuthController auth;

  /// Null turns polling off (tests call [refresh] directly).
  final Duration? pollInterval;

  Ride? _ride;
  Timer? _timer;
  bool _signedIn = false;

  /// Bumped by every user action, so a poll that was already in flight
  /// can't overwrite what the action just did.
  int _generation = 0;
  final _dismissed = <int>{};

  /// One-off message for a snackbar, e.g. "no driver found". Read it with
  /// [takeNotice] so it shows once.
  String? _notice;

  /// The ride to show: active, or finished and waiting for a rating.
  Ride? get ride {
    final r = _ride;
    if (r == null || _dismissed.contains(r.id)) return null;
    return r;
  }

  bool get hasActiveRide => _ride?.status.isActive ?? false;

  String? takeNotice() {
    final n = _notice;
    _notice = null;
    return n;
  }

  void _onAuthChanged() {
    if (auth.isSignedIn == _signedIn) return;
    _signedIn = auth.isSignedIn;
    if (_signedIn) {
      refresh();
    } else {
      _set(null);
    }
  }

  Future<void> refresh() async {
    if (!auth.isSignedIn) return;
    final previous = _ride;
    final generation = _generation;
    Ride? next;
    try {
      next = await api.currentRide();
    } on Unauthenticated {
      return;
    } catch (_) {
      return; // Offline for a moment; try again on the next tick.
    }
    if (generation != _generation) return;
    // The server stops returning a ride once it ends; find out how.
    if (next == null && previous != null && previous.status.isActive) {
      try {
        final ended = await api.ride(previous.id);
        if (ended.status == RideStatus.cancelled &&
            ended.cancelledBy == 'timeout') {
          _notice = 'ما في سائق قبل الطلب. جرّب مرة تانية بعد شوي.';
        } else if (ended.status == RideStatus.cancelled) {
          _notice = 'انلغت الرحلة.';
        }
      } catch (_) {}
      if (generation != _generation) return;
    }
    _set(next);
  }

  Future<void> request(
    RidePoint pickup,
    RidePoint dropoff, {
    String paymentMethod = 'cash',
  }) async {
    _generation++;
    _set(await api.requestRide(pickup, dropoff, paymentMethod: paymentMethod));
  }

  Future<void> cancel() async {
    final r = _ride;
    if (r == null) return;
    _generation++;
    await api.cancelRide(r.id);
    _set(null);
  }

  Future<void> rate(int stars, {String? comment}) async {
    final r = _ride;
    if (r == null) return;
    _generation++;
    await api.rateRide(r.id, stars, comment: comment);
    _notice = 'شكرًا لتقييمك!';
    _set(null);
  }

  /// Close the "rate your trip" panel without rating.
  void dismiss() {
    final r = _ride;
    if (r != null) _dismissed.add(r.id);
    notifyListeners();
  }

  void _set(Ride? ride) {
    _ride = ride;
    final keepPolling = ride != null && ride.status.isActive;
    if (keepPolling && _timer == null && pollInterval != null) {
      _timer = Timer.periodic(pollInterval!, (_) => refresh());
    } else if (!keepPolling) {
      _timer?.cancel();
      _timer = null;
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _timer?.cancel();
    auth.removeListener(_onAuthChanged);
    super.dispose();
  }
}
