import '../../../media/media_item.dart';
import 'home_row.dart';
import 'home_title_key.dart';

/// De-duplicates [rows] in order and drops rows below `minItems`, capping output at [maxRows].
List<HomeRow> dedupeHomeRows(List<HomeRow> rows, {Set<String> heroKeys = const {}, int maxRows = 16}) {
  if (maxRows <= 0 || rows.isEmpty) return const [];

  final shownKeys = Set<String>.of(heroKeys);
  // Titles Keep watching shows. They never repeat in a row below (R6 H1), unless that would leave the row under
  // its minimum (a thin library): then it keeps them rather than vanish.
  final keepKeys = <String>{};
  final result = <HomeRow>[];

  for (final row in rows) {
    final isKeepWatching = row.kind == HomeRowKind.keepWatching;
    final inRowSeen = <String>{};
    final strict = <MediaItem>[];
    final lenient = <MediaItem>[];
    final strictKeys = <String>[];
    final lenientKeys = <String>[];

    for (final item in row.items) {
      final key = homeTitleKey(item);
      if (!inRowSeen.add(key)) continue;
      if (!isKeepWatching && shownKeys.contains(key)) continue;
      if (!isKeepWatching && keepKeys.contains(key)) {
        lenient.add(item);
        lenientKeys.add(key);
        continue;
      }
      strict.add(item);
      strictKeys.add(key);
      lenient.add(item);
      lenientKeys.add(key);
    }

    final useLenient = strict.length < row.minItems && lenient.length >= row.minItems;
    final keptItems = useLenient ? lenient : strict;
    final keptKeys = useLenient ? lenientKeys : strictKeys;
    if (keptItems.length < row.minItems) continue;

    if (isKeepWatching) {
      keepKeys.addAll(keptKeys);
    } else {
      shownKeys.addAll(keptKeys);
    }
    result.add(row.copyWith(items: keptItems));
    if (result.length >= maxRows) break;
  }

  return result;
}
