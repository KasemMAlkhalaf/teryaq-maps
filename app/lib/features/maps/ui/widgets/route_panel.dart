import 'package:flutter/material.dart';

import '../../models/route.dart';

/// Bottom panel while planning a trip: editable start and end, one tab per
/// way to go (car, walk, public transport, taxi) with its time, and the
/// chosen tab's details in [body].
class RoutePanel extends StatelessWidget {
  const RoutePanel({
    super.key,
    required this.from,
    required this.to,
    required this.mode,
    required this.times,
    required this.body,
    required this.onModeChanged,
    required this.onEditFrom,
    required this.onEditTo,
    required this.onSwap,
    required this.onClose,
    this.onStart,
  });

  final Endpoint from;
  final Endpoint to;
  final TripMode mode;

  /// Short time per tab ("8 د"), null while unknown, "—" when unavailable.
  final Map<TripMode, String?> times;
  final Widget body;
  final ValueChanged<TripMode> onModeChanged;
  final VoidCallback onEditFrom;
  final VoidCallback onEditTo;
  final VoidCallback onSwap;
  final VoidCallback onClose;

  /// Starts navigating the chosen way; null hides the button (taxi has its
  /// own, and there's nothing to start before a route is found).
  final VoidCallback? onStart;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    children: [
                      _EndpointField(
                        label: 'من',
                        icon: Icons.trip_origin,
                        color: Colors.green.shade600,
                        endpoint: from,
                        onTap: onEditFrom,
                      ),
                      const SizedBox(height: 6),
                      _EndpointField(
                        label: 'إلى',
                        icon: Icons.place,
                        color: theme.colorScheme.error,
                        endpoint: to,
                        onTap: onEditTo,
                      ),
                    ],
                  ),
                ),
                Column(
                  children: [
                    IconButton(
                      tooltip: 'إنهاء',
                      icon: const Icon(Icons.close),
                      onPressed: onClose,
                    ),
                    IconButton(
                      tooltip: 'تبديل',
                      icon: const Icon(Icons.swap_vert),
                      onPressed: onSwap,
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 8),
              child: Row(
                children: [
                  for (final m in TripMode.values)
                    Expanded(
                      child: _ModeTab(
                        mode: m,
                        time: times[m],
                        selected: m == mode,
                        onTap: () => onModeChanged(m),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 8),
              child: body,
            ),
            if (onStart != null) ...[
              const SizedBox(height: 10),
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 8),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    icon: const Icon(Icons.navigation),
                    label: const Text('بدء'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                    ),
                    onPressed: onStart,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ModeTab extends StatelessWidget {
  const _ModeTab({
    required this.mode,
    required this.time,
    required this.selected,
    required this.onTap,
  });

  final TripMode mode;
  final String? time;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fg = selected ? scheme.onSecondaryContainer : scheme.onSurfaceVariant;
    return Semantics(
      selected: selected,
      button: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: Material(
          color: selected ? scheme.secondaryContainer : Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(
              color: selected ? Colors.transparent : scheme.outlineVariant,
            ),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                children: [
                  Icon(mode.icon, size: 22, color: fg),
                  Text(mode.label, style: TextStyle(fontSize: 12, color: fg)),
                  Text(
                    time ?? '…',
                    style: TextStyle(
                      fontSize: 12,
                      color: fg,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _EndpointField extends StatelessWidget {
  const _EndpointField({
    required this.label,
    required this.icon,
    required this.color,
    required this.endpoint,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final Color color;
  final Endpoint endpoint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Icon(icon, size: 18, color: color),
              const SizedBox(width: 8),
              Text('$label:', style: theme.textTheme.labelMedium),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  endpoint.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: endpoint.isMyLocation
                        ? theme.colorScheme.primary
                        : null,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
