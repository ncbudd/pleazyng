import 'package:flutter/foundation.dart';

import '../../../media/media_item.dart';

/// An inclusive calendar window (in local dates) used for seasonal Home rows.
///
/// A window may wrap across the new year (when [startMonth]/[startDay] falls
/// after [endMonth]/[endDay]).
@immutable
class SeasonalWindow {
  final String id;
  final int startMonth;
  final int startDay;
  final int endMonth;
  final int endDay;
  final List<String> keywords;

  const SeasonalWindow({
    required this.id,
    required this.startMonth,
    required this.startDay,
    required this.endMonth,
    required this.endDay,
    required this.keywords,
  });

  /// Returns whether [day] (converted to local time) falls within this window, inclusively.
  bool contains(DateTime day) {
    final local = day.toLocal();
    final value = local.month * 100 + local.day;
    final start = startMonth * 100 + startDay;
    final end = endMonth * 100 + endDay;
    if (start <= end) {
      return value >= start && value <= end;
    }
    return value >= start || value <= end;
  }
}

/// Built-in seasonal windows used by [SeasonalCalendar].
const List<SeasonalWindow> defaultSeasonalWindows = [
  SeasonalWindow(
    id: 'christmas',
    startMonth: 11,
    startDay: 20,
    endMonth: 12,
    endDay: 31,
    keywords: ['christmas', 'holiday', 'holidays', 'xmas'],
  ),
  SeasonalWindow(
    id: 'halloween',
    startMonth: 10,
    startDay: 1,
    endMonth: 10,
    endDay: 31,
    keywords: ['halloween', 'spooky'],
  ),
  SeasonalWindow(id: 'thanksgiving', startMonth: 11, startDay: 1, endMonth: 11, endDay: 19, keywords: ['thanksgiving']),
  SeasonalWindow(
    id: 'valentines',
    startMonth: 2,
    startDay: 1,
    endMonth: 2,
    endDay: 14,
    keywords: ['valentine', 'valentines', 'romance'],
  ),
  SeasonalWindow(id: 'summer', startMonth: 6, startDay: 21, endMonth: 8, endDay: 31, keywords: ['summer']),
];

/// Resolves which [SeasonalWindow], if any, is active on a given day.
@immutable
class SeasonalCalendar {
  final List<SeasonalWindow> windows;

  const SeasonalCalendar([this.windows = defaultSeasonalWindows]);

  /// Returns the first window in [windows] containing [day] in local time, or null.
  SeasonalWindow? activeOn(DateTime day) {
    final local = day.toLocal();
    for (final window in windows) {
      if (window.contains(local)) return window;
    }
    return null;
  }
}

/// Returns whether [text] contains any of [keywords] as a case-insensitive whole word.
bool seasonalTextMatches(String text, List<String> keywords) {
  if (text.isEmpty || keywords.isEmpty) return false;
  final escaped = <String>[
    for (final keyword in keywords)
      if (keyword.trim().isNotEmpty) RegExp.escape(keyword.trim()),
  ];
  if (escaped.isEmpty) return false;
  final pattern = RegExp('\\b(?:${escaped.join('|')})\\b', caseSensitive: false);
  return pattern.hasMatch(text);
}

/// Returns whether [item] matches [window] on its title, genres, collections, or labels.
bool seasonalItemMatches(MediaItem item, SeasonalWindow window) {
  final keywords = window.keywords;
  if (keywords.isEmpty) return false;
  final title = item.title;
  if (title != null && seasonalTextMatches(title, keywords)) return true;
  final lists = [item.genres, item.collections, item.labels];
  for (final values in lists) {
    if (values == null) continue;
    for (final value in values) {
      if (seasonalTextMatches(value, keywords)) return true;
    }
  }
  return false;
}
