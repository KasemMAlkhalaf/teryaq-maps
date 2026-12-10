import 'package:flutter/material.dart';

import '../../../core/format.dart';
import '../../taxi/models/ride.dart' show formatFare;
import '../models/transit.dart';
import 'transit_widgets.dart';

/// The "مواصلات" tab of the directions panel: alternative ways by bus or
/// microbus, and the step-by-step of the chosen one.
class TransitPlanView extends StatelessWidget {
  const TransitPlanView({
    super.key,
    required this.options,
    required this.loading,
    required this.selected,
    required this.onSelect,
    this.error,
    this.onStopTap,
    this.onIntercity,
  });

  final List<TransitOption>? options;
  final bool loading;
  final String? error;
  final int selected;
  final ValueChanged<int> onSelect;

  /// Opens a boarding stop's live arrivals.
  final ValueChanged<PlanLeg>? onStopTap;

  /// Opens the full intercity timetable search.
  final VoidCallback? onIntercity;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final options = this.options;

    if (options == null && loading) {
      return const Row(
        children: [
          SizedBox.square(
            dimension: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          SizedBox(width: 12),
          Text('عم ندوّر على مواصلات…'),
        ],
      );
    }
    if (error != null || options == null) {
      return Text(
        error ?? 'تعذّر تحميل المواصلات.',
        style: TextStyle(color: theme.colorScheme.error),
      );
    }
    if (options.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'ما في مواصلات أسرع من المشي لهالمشوار، أو ما في خطوط قريبة. '
            'جرّب المشي أو التكسي.',
          ),
          if (onIntercity != null)
            TextButton.icon(
              icon: const Icon(Icons.directions_bus_filled),
              label: const Text('السفر بين المحافظات'),
              onPressed: onIntercity,
            ),
        ],
      );
    }

    final option = options[selected.clamp(0, options.length - 1)];
    final intercity = option.rides.any(
      (l) => l.line?.type == TransitType.intercity,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (options.length > 1) ...[
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (var i = 0; i < options.length; i++)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 8),
                    child: ChoiceChip(
                      selected: i == selected,
                      onSelected: (_) => onSelect(i),
                      label: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            formatDuration(
                              Duration(minutes: options[i].totalMinutes),
                            ),
                          ),
                          const SizedBox(width: 6),
                          for (final ride in options[i].rides)
                            Padding(
                              padding: const EdgeInsetsDirectional.only(
                                start: 2,
                              ),
                              child: LineBadge(line: ride.line!, size: 20),
                            ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
        ],
        Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: formatDuration(Duration(minutes: option.totalMinutes)),
                style: theme.textTheme.headlineSmall?.copyWith(
                  color: theme.colorScheme.primary,
                  fontWeight: FontWeight.bold,
                ),
              ),
              TextSpan(
                text:
                    '  ·  ${formatFare(option.fare)}'
                    '${option.walkMeters > 0 ? '  ·  ${formatDistance(option.walkMeters)} مشي' : ''}'
                    '${option.transfers > 0 ? '  ·  تبديل ${option.transfers == 1 ? 'مرة' : '${option.transfers} مرات'}' : ''}',
                style: theme.textTheme.bodyMedium,
              ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 200),
          child: SingleChildScrollView(
            child: Column(
              children: [
                for (var i = 0; i < option.legs.length; i++)
                  _LegTile(
                    leg: option.legs[i],
                    last: i == option.legs.length - 1,
                    onStopTap: onStopTap,
                  ),
              ],
            ),
          ),
        ),
        if (intercity && onIntercity != null)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              onPressed: onIntercity,
              child: const Text('مواعيد ورحلات تانية بين المحافظات'),
            ),
          ),
      ],
    );
  }
}

class _LegTile extends StatelessWidget {
  const _LegTile({required this.leg, required this.last, this.onStopTap});

  final PlanLeg leg;
  final bool last;
  final ValueChanged<PlanLeg>? onStopTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final small = theme.textTheme.bodySmall;

    switch (leg.type) {
      case LegType.walk:
      case LegType.taxi:
        final walk = leg.type == LegType.walk;
        final where = leg.toLabel == null
            ? (last ? 'للوجهة' : '')
            : (walk ? 'لموقف ${leg.toLabel}' : 'لـ${leg.toLabel}');
        return ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          leading: Icon(walk ? Icons.directions_walk : Icons.local_taxi),
          title: Text('${walk ? 'امشِ' : 'تكسي'} $where'),
          subtitle: Text(
            '${formatDistance(leg.distanceMeters)} · ${leg.minutes} د',
            style: small,
          ),
        );
      case LegType.ride:
        final line = leg.line!;
        final String when;
        if (leg.departsAt != null) {
          when = 'انطلاق ${leg.departsAt}';
        } else if (leg.nextPlate != null) {
          when = leg.waitMinutes == 0 ? 'عم يوصل' : 'بعد ${leg.waitMinutes} د';
        } else {
          when = 'كل ~${leg.waitMinutes} د';
        }
        return ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          leading: LineBadge(line: line, size: 30),
          title: Text(
            'اركب ${line.type.label} ${line.name}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text(
            'من ${leg.fromLabel}، انزل بـ${leg.toLabel} · '
            '${leg.stops} ${leg.stops == 1 ? 'موقف' : 'مواقف'} · ${leg.minutes} د',
            style: small,
          ),
          trailing: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (leg.nextPlate != null)
                Icon(Icons.sensors, size: 14, color: theme.colorScheme.primary),
              Text(
                when,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: leg.nextPlate != null || leg.departsAt != null
                      ? theme.colorScheme.primary
                      : null,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          onTap: leg.boardStopId == null || onStopTap == null
              ? null
              : () => onStopTap!(leg),
        );
    }
  }
}
