import 'package:flutter/material.dart';

import '../models/transit.dart';

/// Round badge in the line's color with its number (or type icon).
class LineBadge extends StatelessWidget {
  const LineBadge({super.key, required this.line, this.size = 36});

  final TransitLineSummary line;
  final double size;

  @override
  Widget build(BuildContext context) {
    final code = line.code;
    return CircleAvatar(
      radius: size / 2,
      backgroundColor: line.color,
      foregroundColor: Colors.white,
      child: code == null || code.isEmpty
          ? Icon(line.type.icon, size: size * 0.55)
          : Text(
              code,
              style: TextStyle(
                fontSize: size * 0.36,
                fontWeight: FontWeight.bold,
              ),
            ),
    );
  }
}

class LineChip extends StatelessWidget {
  const LineChip({super.key, required this.line, this.onTap});

  final TransitLineSummary line;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return ActionChip(
      avatar: Icon(line.type.icon, size: 18, color: line.color),
      label: Text(line.name),
      side: BorderSide(color: line.color.withValues(alpha: 0.6)),
      onPressed: onTap,
    );
  }
}

/// Map marker for a stop.
class StopMarker extends StatelessWidget {
  const StopMarker({super.key, required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.white,
        shape: BoxShape.circle,
        border: Border.all(color: color, width: 2.5),
        boxShadow: const [BoxShadow(blurRadius: 3, color: Colors.black26)],
      ),
      child: Icon(Icons.directions_bus, size: 15, color: color),
    );
  }
}

/// Map marker for a live bus/microbus.
class VehicleMarker extends StatelessWidget {
  const VehicleMarker({super.key, required this.line});

  final TransitLineSummary line;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: line.color,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.white, width: 2),
        boxShadow: const [BoxShadow(blurRadius: 5, color: Colors.black38)],
      ),
      child: Icon(line.type.icon, size: 20, color: Colors.white),
    );
  }
}
