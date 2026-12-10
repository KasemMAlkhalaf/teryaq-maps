/// Arabic, user-facing formatting for distances and durations.
String formatDistance(double meters) => meters < 1000
    ? '${meters.round()} م'
    : '${(meters / 1000).toStringAsFixed(meters < 10000 ? 1 : 0)} كم';

String formatDuration(Duration d) {
  final minutes = (d.inSeconds / 60).ceil();
  if (minutes < 60) return '$minutes د';
  final hours = minutes ~/ 60;
  final rest = minutes % 60;
  return rest == 0 ? '$hours س' : '$hours س $rest د';
}
