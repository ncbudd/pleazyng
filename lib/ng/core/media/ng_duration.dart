/// One runtime formatter for the TV pages, so a title reads the same length everywhere (Home, detail pages, the
/// player's Ends time).
library;

/// Whole minutes of [ms], rounded down, as the app's own duration text and the clock arithmetic read them.
int ngWholeMinutes(int ms) => ms ~/ Duration.millisecondsPerMinute;

/// "2h 52m", "2h", "47 min"; empty for no length.
String ngRuntime(int? ms) {
  if (ms == null || ms <= 0) return '';
  final minutes = ngWholeMinutes(ms).clamp(1, 1 << 30);
  final h = minutes ~/ 60;
  final m = minutes % 60;
  if (h == 0) return '$m min';
  return m == 0 ? '${h}h' : '${h}h ${m}m';
}
