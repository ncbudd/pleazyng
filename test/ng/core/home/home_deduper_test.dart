import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/ng/core/home/home_deduper.dart';
import 'package:plezy/ng/core/home/home_row.dart';
import 'package:plezy/ng/core/home/home_title_key.dart';

import '../../../test_helpers/media_items.dart';

List<MediaItem> _movies(String prefix, int count) => [
  for (var i = 1; i <= count; i++) testMediaItem(id: '$prefix-$i', kind: MediaKind.movie, serverId: 's1'),
];

void main() {
  group('dedupeHomeRows', () {
    test('allows a title in keepWatching and one later row, then drops a third appearance', () {
      final shared = testMediaItem(id: 'shared', kind: MediaKind.movie, serverId: 's1');
      final keepWatching = HomeRow(
        id: 'kw',
        kind: HomeRowKind.keepWatching,
        title: 'Keep Watching',
        shape: HomeCardShape.landscape,
        items: [shared, shared],
      );
      final row1 = HomeRow(
        id: 'r1',
        kind: HomeRowKind.justAddedMovies,
        title: 'Just Added',
        shape: HomeCardShape.poster,
        items: [shared, ..._movies('r1', 5)],
      );
      final row2 = HomeRow(
        id: 'r2',
        kind: HomeRowKind.serverHub,
        title: 'Top Movies',
        shape: HomeCardShape.poster,
        items: [shared, ..._movies('r2', 6)],
      );

      final result = dedupeHomeRows([keepWatching, row1, row2]);
      expect(result, hasLength(3));
      expect(result[0].items.map((i) => i.id).toList(), ['shared']);
      expect(result[1].items.first.id, 'shared');
      expect(result[2].items.any((i) => i.id == 'shared'), isFalse);
      expect(result[2].items, hasLength(6));
    });

    test('drops heroKeys from regular rows but preserves them in keepWatching', () {
      final hero = testMediaItem(id: 'hero-1', kind: MediaKind.movie, serverId: 's1');
      final keepWatching = HomeRow(
        id: 'kw',
        kind: HomeRowKind.keepWatching,
        title: 'Keep Watching',
        shape: HomeCardShape.landscape,
        items: [hero],
      );
      final row = HomeRow(
        id: 'r1',
        kind: HomeRowKind.serverHub,
        title: 'Featured',
        shape: HomeCardShape.poster,
        items: [hero, ..._movies('m', 6)],
      );

      final result = dedupeHomeRows([keepWatching, row], heroKeys: {homeTitleKey(hero)});
      expect(result, hasLength(2));
      expect(result[0].items.map((i) => i.id).toList(), ['hero-1']);
      expect(result[1].items.any((i) => i.id == 'hero-1'), isFalse);
      expect(result[1].items, hasLength(6));
    });

    test('drops a short row without consuming its items for subsequent rows', () {
      final reusable = testMediaItem(id: 'reusable', kind: MediaKind.movie, serverId: 's1');
      final hero = testMediaItem(id: 'hero', kind: MediaKind.movie, serverId: 's1');
      final shortRow = HomeRow(
        id: 'short',
        kind: HomeRowKind.serverHub,
        title: 'Short Row',
        shape: HomeCardShape.poster,
        items: [hero, reusable, ..._movies('s', 4)],
      );
      final laterRow = HomeRow(
        id: 'later',
        kind: HomeRowKind.discovery,
        title: 'Later Row',
        shape: HomeCardShape.poster,
        items: [reusable, ..._movies('l', 5)],
      );

      final result = dedupeHomeRows([shortRow, laterRow], heroKeys: {homeTitleKey(hero)});
      expect(result, hasLength(1));
      expect(result.single.id, 'later');
      expect(result.single.items.first.id, 'reusable');
    });

    test('caps returned rows at maxRows', () {
      final rows = [
        for (var r = 1; r <= 5; r++)
          HomeRow(
            id: 'row-$r',
            kind: HomeRowKind.serverHub,
            title: 'Row $r',
            shape: HomeCardShape.poster,
            items: _movies('r$r', 6),
          ),
      ];

      final result = dedupeHomeRows(rows, maxRows: 3);
      expect(result.map((r) => r.id).toList(), ['row-1', 'row-2', 'row-3']);
    });
  });
}
