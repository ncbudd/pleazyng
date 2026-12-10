import '../../../media/media_item.dart';
import 'home_row.dart';
import 'home_title_key.dart';

/// De-duplicates [rows] in order and drops rows below `minItems`, capping output at [maxRows].
List<HomeRow> dedupeHomeRows(List<HomeRow> rows, {Set<String> heroKeys = const {}, int maxRows = 16}) {
  if (maxRows <= 0 || rows.isEmpty) return const [];

  final shownKeys = Set<String>.of(heroKeys);
  final result = <HomeRow>[];

  for (final row in rows) {
    final isKeepWatching = row.kind == HomeRowKind.keepWatching;
    final inRowSeen = <String>{};
    final keptItems = <MediaItem>[];
    final keptKeys = <String>[];

    for (final item in row.items) {
      final key = homeTitleKey(item);
      if (!inRowSeen.add(key)) continue;
      if (!isKeepWatching && shownKeys.contains(key)) continue;
      keptItems.add(item);
      keptKeys.add(key);
    }

    if (keptItems.length < row.minItems) continue;

    if (!isKeepWatching) {
      shownKeys.addAll(keptKeys);
    }
    result.add(row.copyWith(items: keptItems));
    if (result.length >= maxRows) break;
  }

  return result;
}
