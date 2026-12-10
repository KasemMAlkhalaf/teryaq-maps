import 'package:flutter/material.dart';

import '../../../../core/format.dart';

/// The next instruction, shown across the top while navigating.
class NavigationBanner extends StatelessWidget {
  const NavigationBanner({
    super.key,
    required this.icon,
    required this.title,
    this.distanceMeters,
    this.subtitle,
    this.leading,
  });

  final IconData icon;
  final String title;

  /// Metres until the instruction applies.
  final double? distanceMeters;
  final String? subtitle;

  /// Replaces the icon (a line badge for a bus).
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Material(
      elevation: 4,
      color: scheme.primary,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Row(
          children: [
            leading ??
                // Turn arrows mean the real left and right, so they never
                // flip with the Arabic layout.
                Icon(
                  icon,
                  size: 40,
                  color: scheme.onPrimary,
                  textDirection: TextDirection.ltr,
                ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (distanceMeters != null)
                    Text(
                      formatDistance(_rounded(distanceMeters!)),
                      style: text.headlineSmall?.copyWith(
                        color: scheme.onPrimary,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  Text(
                    title,
                    style: text.titleMedium?.copyWith(color: scheme.onPrimary),
                  ),
                  if (subtitle != null)
                    Text(
                      subtitle!,
                      style: text.bodyMedium?.copyWith(
                        color: scheme.onPrimary.withValues(alpha: 0.85),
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

  /// Rounded the way people say it: 10 m steps near, 50 m steps further.
  static double _rounded(double m) => m < 100
      ? (m / 10).round() * 10.0
      : m < 1000
      ? (m / 50).round() * 50.0
      : m;
}

/// Bottom panel while navigating: what's left, and the way out.
class NavigationPanel extends StatelessWidget {
  const NavigationPanel({
    super.key,
    required this.remaining,
    required this.onEnd,
    this.remainingMeters,
    this.arrived = false,
    this.notice,
    this.steps,
    this.now,
  });

  final Duration remaining;
  final double? remainingMeters;
  final bool arrived;

  /// A warning line, e.g. off the route.
  final String? notice;

  /// Back/next controls for transit steps.
  final Widget? steps;
  final VoidCallback onEnd;

  /// For tests; defaults to the clock.
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final eta = (now ?? DateTime.now()).add(remaining);
    String two(int n) => n.toString().padLeft(2, '0');

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (arrived)
              Row(
                children: [
                  Icon(
                    Icons.flag_circle,
                    size: 36,
                    color: Colors.green.shade600,
                  ),
                  const SizedBox(width: 12),
                  Text('وصلت لوجهتك', style: theme.textTheme.headlineSmall),
                ],
              )
            else
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: formatDuration(remaining),
                      style: theme.textTheme.headlineSmall?.copyWith(
                        color: theme.colorScheme.primary,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    TextSpan(
                      text: [
                        if (remainingMeters != null)
                          formatDistance(remainingMeters!),
                        'الوصول ${two(eta.hour)}:${two(eta.minute)}',
                      ].map((s) => '  ·  $s').join(),
                      style: theme.textTheme.titleMedium,
                    ),
                  ],
                ),
              ),
            if (notice != null) ...[
              const SizedBox(height: 6),
              Row(
                children: [
                  Icon(
                    Icons.info_outline,
                    size: 18,
                    color: theme.colorScheme.error,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      notice!,
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
                  ),
                ],
              ),
            ],
            if (steps != null) ...[const SizedBox(height: 8), steps!],
            const SizedBox(height: 10),
            arrived
                ? FilledButton.icon(
                    icon: const Icon(Icons.check),
                    label: const Text('تمام'),
                    onPressed: onEnd,
                  )
                : OutlinedButton.icon(
                    icon: const Icon(Icons.close),
                    label: const Text('إنهاء الملاحة'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: theme.colorScheme.error,
                    ),
                    onPressed: onEnd,
                  ),
          ],
        ),
      ),
    );
  }
}
