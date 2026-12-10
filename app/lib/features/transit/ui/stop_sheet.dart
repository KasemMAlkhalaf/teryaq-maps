import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/api_client.dart';
import '../../../core/format.dart';
import '../data/transit_api.dart';
import '../models/transit.dart';
import 'transit_widgets.dart';

/// A stop: which lines serve it and when the next vehicles arrive.
/// Refreshes on its own while open.
class StopSheet extends StatefulWidget {
  const StopSheet({
    super.key,
    required this.api,
    required this.stop,
    this.refreshEvery = const Duration(seconds: 15),
  });

  final TransitApi api;
  final TransitStop stop;

  /// Null turns auto-refresh off (tests).
  final Duration? refreshEvery;

  @override
  State<StopSheet> createState() => _StopSheetState();
}

class _StopSheetState extends State<StopSheet> {
  StopDetail? _detail;
  String? _error;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
    if (widget.refreshEvery != null) {
      _timer = Timer.periodic(widget.refreshEvery!, (_) => _load());
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final detail = await widget.api.stop(widget.stop.id);
      if (mounted) {
        setState(() {
          _detail = detail;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted && _detail == null) {
        setState(
          () => _error = e is ApiException ? e.message : 'تعذّر تحميل الموقف.',
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final detail = _detail;
    final lines = detail?.stop.lines ?? widget.stop.lines;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.signpost_outlined),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    widget.stop.name,
                    style: theme.textTheme.titleLarge,
                  ),
                ),
                if (widget.stop.distanceMeters case final d?)
                  Text(formatDistance(d), style: theme.textTheme.bodySmall),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [for (final line in lines) LineChip(line: line)],
            ),
            const Divider(height: 24),
            Text('المركبات القادمة', style: theme.textTheme.titleSmall),
            const SizedBox(height: 4),
            if (_error != null)
              Text(_error!, style: TextStyle(color: theme.colorScheme.error))
            else if (detail == null)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (detail.arrivals.isEmpty && detail.departures.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text('ما في مركبات متصلة على هالخطوط هلأ.'),
              )
            else
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 280),
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final a in detail.arrivals.take(8))
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: LineBadge(line: a.line),
                        title: Text(
                          a.line.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text('${a.line.type.label} · ${a.plate}'),
                        trailing: Text(
                          a.minutes == 0 ? 'عم يوصل' : 'بعد ${a.minutes} د',
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: theme.colorScheme.primary,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    for (final d in detail.departures)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: LineBadge(line: d.line),
                        title: Text(
                          d.line.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(d.line.operator ?? d.line.type.label),
                        trailing: Text(
                          'انطلاق ${d.departsAt}',
                          style: theme.textTheme.titleSmall,
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
