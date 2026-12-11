import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/media_hub.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/ng/core/home/home_row.dart';
import 'package:plezy/ng/tv/focus/ng_focus_key.dart';
import 'package:plezy/ng/tv/home/ng_hero_band.dart';
import 'package:plezy/ng/tv/home/ng_home_cards.dart';
import 'package:plezy/ng/tv/home/ng_home_view_all.dart';
import 'package:plezy/ng/tv/theme/ng_tokens.dart';

import '../../test_helpers/media_items.dart';
import '../harness/ng_tv_harness.dart';

MediaItem _movie(String id) => testMediaItem(id: id, kind: MediaKind.movie, title: 'Movie $id', serverId: 'tower');

final _root = NgFocusKey('band-test');
NgFocusKey _row(int r) => _root.child('row:$r');
NgFocusKey _item(int r, int i) => _row(r).child('item:$i');

Future<List<String>> _pumpBand(WidgetTester tester, {required List<NgBandRow> rows, List<String>? calls}) async {
  final log = calls ?? <String>[];
  await pumpNgTv(
    tester,
    Material(
      color: NgTokens.tv.base,
      child: NgBandRows(
        rows: rows,
        left: 12,
        rowsTop: 40,
        rowKey: _row,
        itemKey: _item,
        onKey: (r, i, key) {
          log.add('key:$r:$i:${key.name}');
          return false;
        },
        cardBuilder: (context, row, r, i, card) => NgHomeCard(
          item: row.items[i],
          shape: row.shape,
          size: card.size,
          focusKey: card.focusKey,
          onKey: card.onKey,
          onFocused: card.onFocused,
          artwork: const ColoredBox(color: Color(0xFF222222)),
        ),
      ),
    ),
  );
  return log;
}

void main() {
  testWidgets('a row with View all ends with the tile: Right reaches it, OK opens the hub, Left goes back', (
    tester,
  ) async {
    var opened = 0;
    final rows = [
      NgBandRow(
        id: 'hub:s:top',
        title: 'Top in Movies',
        shape: HomeCardShape.poster,
        items: [_movie('1'), _movie('2')],
        onViewAll: () => opened++,
      ),
      NgBandRow(id: 'plain', title: 'Plain', shape: HomeCardShape.poster, items: [_movie('3')]),
    ];
    await _pumpBand(tester, rows: rows);
    expect(find.text(t.common.viewAll), findsOneWidget);
    expect(find.byKey(const ValueKey('ng-row-view-all-plain')), findsNothing);

    ngTvController.focus(_item(0, 1));
    await tester.pump();
    await pressKey(tester, LogicalKeyboardKey.arrowRight);
    expect(focusedNgKey(tester), _row(0).child('view-all'));
    await pressKey(tester, LogicalKeyboardKey.select);
    expect(opened, 1);

    await pressKey(tester, LogicalKeyboardKey.arrowLeft);
    expect(focusedNgKey(tester), _item(0, 1));
    await pressKey(tester, LogicalKeyboardKey.arrowRight);
    await pressKey(tester, LogicalKeyboardKey.arrowDown);
    expect(focusedNgKey(tester)?.isWithin(_row(1)), isTrue);
  });

  testWidgets('Up from the tile of the first row is the page\'s, with a real card index', (tester) async {
    final rows = [
      NgBandRow(id: 'hub:s:top', title: 'Top', shape: HomeCardShape.poster, items: [_movie('1')], onViewAll: () {}),
    ];
    final log = await _pumpBand(tester, rows: rows);
    ngTvController.focus(_row(0).child('view-all'));
    await tester.pump();
    await pressKey(tester, LogicalKeyboardKey.arrowUp);
    expect(log, ['key:0:0:up']);
  });

  group('which hub a row opens', () {
    final continueHub = MediaHub(
      id: 'home.continue',
      title: 'Continue',
      type: 'mixed',
      items: const [],
      more: true,
    );
    final topHub = MediaHub(
      id: '/hubs/top',
      identifier: 'movie.top',
      title: 'Top',
      type: 'movie',
      items: const [],
      more: true,
      serverId: 'tower',
    );
    HomeRow row(String id, HomeRowKind kind) =>
        HomeRow(id: id, kind: kind, title: id, shape: HomeCardShape.poster, items: const []);

    test('a server hub row finds its hub by server and identifier', () {
      expect(
        NgHomeViewAll.hubFor(row('hub:tower:movie.top', HomeRowKind.serverHub), [continueHub, topHub]),
        same(topHub),
      );
      expect(NgHomeViewAll.hubFor(row('hub:other:movie.top', HomeRowKind.serverHub), [topHub]), isNull);
    });

    test('Keep watching uses the Continue Watching hub; other kinds have none', () {
      expect(
        NgHomeViewAll.hubFor(row('keep-watching', HomeRowKind.keepWatching), [topHub, continueHub]),
        same(continueHub),
      );
      expect(NgHomeViewAll.hubFor(row('seasonal', HomeRowKind.seasonal), [topHub, continueHub]), isNull);
    });
  });
}
