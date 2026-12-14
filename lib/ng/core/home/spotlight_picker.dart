import 'dart:math' as math;

import '../../../media/media_item.dart';
import '../../../media/media_kind.dart';
import 'home_title_key.dart';

/// Picks up to [count] spotlight items from [candidates] deterministically for [day] and [seed].
///
/// Normally only unstarted movies and shows qualify. [fallback] is for when the hub rows have not arrived:
/// the picks then come from Keep watching and recently added, so started titles and episodes qualify too.
List<MediaItem> pickSpotlight(
  List<MediaItem> candidates, {
  required DateTime day,
  required String seed,
  int count = 6,
  bool fallback = false,
}) {
  if (count <= 0 || candidates.isEmpty) return const [];

  final seenKeys = <String>{};
  final eligible = <(int, MediaItem)>[];
  var order = 0;

  for (final item in candidates) {
    final kindOk =
        item.kind == MediaKind.movie || item.kind == MediaKind.show || (fallback && item.kind == MediaKind.episode);
    if (!kindOk) continue;
    if (item.isWatched || (!fallback && item.hasActiveProgress)) continue;
    if (!_hasBackdrop(item)) continue;
    final summary = item.summary?.trim();
    if (summary == null || summary.length < 40) continue;
    if (!seenKeys.add(homeTitleKey(item))) continue;
    eligible.add((order++, item));
  }

  if (eligible.isEmpty) return const [];

  // A title with a clear logo makes the better hero; when enough have one, only those are picked (R8).
  bool hasLogo(MediaItem item) => (item.clearLogoPath ?? '').isNotEmpty;
  if (eligible.where((e) => hasLogo(e.$2)).length >= count) eligible.removeWhere((e) => !hasLogo(e.$2));

  eligible.sort((a, b) {
    final ratingA = a.$2.rating ?? 0.0;
    final ratingB = b.$2.rating ?? 0.0;
    final ratingCmp = ratingB.compareTo(ratingA);
    if (ratingCmp != 0) return ratingCmp;

    final addedA = a.$2.addedAt;
    final addedB = b.$2.addedAt;
    if (addedA != addedB) {
      if (addedA == null) return 1;
      if (addedB == null) return -1;
      return addedB.compareTo(addedA);
    }
    return a.$1.compareTo(b.$1);
  });

  final poolLimit = math.max(count * 3, count);
  final pool = [for (final entry in eligible.take(poolLimit)) entry.$2];

  final localDay = day.toLocal();
  final formattedDay =
      '${localDay.year.toString().padLeft(4, '0')}-'
      '${localDay.month.toString().padLeft(2, '0')}-'
      '${localDay.day.toString().padLeft(2, '0')}';
  final seedValue = _stableHash31('$seed|$formattedDay');
  pool.shuffle(math.Random(seedValue));

  return pool.length <= count ? pool : pool.sublist(0, count);
}

bool _hasBackdrop(MediaItem item) {
  final artPath = item.artPath;
  if (artPath != null && artPath.isNotEmpty) return true;
  final backdrops = item.backdropPaths;
  return backdrops != null && backdrops.any((path) => path.isNotEmpty);
}

int _stableHash31(String input) {
  var hash = 0x811c9dc5;
  for (final unit in input.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0xffffffff;
  }
  hash ^= hash >> 16;
  hash = (hash * 0x85ebca6b) & 0xffffffff;
  hash ^= hash >> 13;
  hash = (hash * 0xc2b2ae35) & 0xffffffff;
  hash ^= hash >> 16;
  return hash & 0x7fffffff;
}
