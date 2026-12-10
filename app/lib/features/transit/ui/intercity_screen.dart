import 'package:flutter/material.dart';

import '../../../core/api_client.dart';
import '../../../core/format.dart';
import '../../taxi/models/ride.dart' show formatFare;
import '../data/transit_api.dart';
import '../models/transit.dart';
import 'transit_widgets.dart';

/// Search trips between governorates. Pops with a line id to show it on the map.
class IntercityScreen extends StatefulWidget {
  const IntercityScreen({super.key, required this.api, this.today});

  final TransitApi api;

  /// Overrides the clock (tests).
  final DateTime? today;

  @override
  State<IntercityScreen> createState() => _IntercityScreenState();
}

class _IntercityScreenState extends State<IntercityScreen> {
  List<String>? _cities;
  String? _from;
  String? _to;
  late DateTime _date;
  List<IntercityTrip>? _trips;
  bool _searching = false;
  String? _error;

  DateTime get _today {
    final now = widget.today ?? DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  @override
  void initState() {
    super.initState();
    _date = _today;
    _loadCities();
  }

  Future<void> _loadCities() async {
    try {
      final cities = await widget.api.cities();
      if (!mounted) return;
      setState(() {
        _cities = cities;
        _from = cities.contains('دمشق') ? 'دمشق' : cities.firstOrNull;
      });
    } catch (e) {
      if (mounted) setState(() => _error = _message(e));
    }
  }

  static String _message(Object e) =>
      e is ApiException ? e.message : 'تعذّر الاتصال بالخادم.';

  Future<void> _search() async {
    if (_from == null || _to == null) return;
    setState(() {
      _searching = true;
      _error = null;
    });
    try {
      final trips = await widget.api.trips(from: _from!, to: _to!, date: _date);
      if (mounted) setState(() => _trips = trips);
    } catch (e) {
      if (mounted) setState(() => _error = _message(e));
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  void _swap() {
    setState(() {
      final from = _from;
      _from = _to;
      _to = from;
      _trips = null;
    });
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: _today,
      lastDate: _today.add(const Duration(days: 60)),
    );
    if (picked != null) {
      setState(() {
        _date = picked;
        _trips = null;
      });
      if (_to != null) _search();
    }
  }

  String get _dateLabel {
    final days = _date.difference(_today).inDays;
    if (days == 0) return 'اليوم';
    if (days == 1) return 'بكرا';
    return '${_date.day}/${_date.month}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cities = _cities;

    Widget cityField(String label, String? value, ValueChanged<String?> set) =>
        DropdownButtonFormField<String>(
          initialValue: value,
          decoration: InputDecoration(
            labelText: label,
            border: const OutlineInputBorder(),
          ),
          items: [
            for (final c in cities ?? const <String>[])
              DropdownMenuItem(value: c, child: Text(c)),
          ],
          onChanged: (v) {
            set(v);
            setState(() => _trips = null);
          },
        );

    return Scaffold(
      appBar: AppBar(title: const Text('السفر بين المحافظات')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (cities == null && _error == null)
            const LinearProgressIndicator()
          else if (cities != null) ...[
            Row(
              children: [
                Expanded(
                  child: Column(
                    children: [
                      cityField('من', _from, (v) => _from = v),
                      const SizedBox(height: 12),
                      cityField('إلى', _to, (v) => _to = v),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'تبديل',
                  icon: const Icon(Icons.swap_vert),
                  onPressed: _swap,
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.event),
                    label: Text(_dateLabel),
                    onPressed: _pickDate,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.icon(
                    icon: _searching
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.search),
                    label: const Text('ابحث'),
                    onPressed: _to == null || _from == null || _searching
                        ? null
                        : _search,
                  ),
                ),
              ],
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
          ],
          if (_trips case final trips?) ...[
            const SizedBox(height: 20),
            if (trips.isEmpty)
              const Text(
                'ما في رحلات باقية بهاليوم بين هالمدينتين. جرّب يوم تاني.',
              )
            else ...[
              Text(
                '${trips.length} رحلة · $_from ← $_to',
                style: theme.textTheme.titleSmall,
              ),
              const SizedBox(height: 8),
              for (final trip in trips)
                _TripCard(
                  trip: trip,
                  onTap: () => Navigator.pop(context, trip.line.id),
                ),
              const SizedBox(height: 8),
              Text(
                'حجز المقاعد من التطبيق جاي قريبًا. هلأ الحجز من الكراج.',
                style: theme.textTheme.bodySmall,
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _TripCard extends StatelessWidget {
  const _TripCard({required this.trip, required this.onTap});

  final IntercityTrip trip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final time = theme.textTheme.titleLarge?.copyWith(
      fontWeight: FontWeight.bold,
    );
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  // Departure first (right, in Arabic), arrow toward arrival.
                  Text(trip.departsAt, style: time),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 8),
                    // arrow_forward mirrors in RTL, so it points left.
                    child: Icon(Icons.arrow_forward, size: 18),
                  ),
                  Text(trip.arrivesAt, style: time),
                  if (trip.nextDay)
                    Text(
                      ' +1',
                      // Otherwise RTL shows it as "1+".
                      textDirection: TextDirection.ltr,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.error,
                      ),
                    ),
                  const Spacer(),
                  Text(
                    formatFare(trip.price),
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: theme.colorScheme.primary,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                '${trip.fromStop} ← ${trip.toStop} · ${formatDuration(trip.duration)}',
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  LineBadge(line: trip.line, size: 22),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      trip.line.operator ?? trip.line.name,
                      style: theme.textTheme.bodySmall,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (trip.seats case final seats?)
                    Text('$seats مقعد', style: theme.textTheme.bodySmall),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
