import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/library_filter_result.dart';
import 'package:plezy/media/library_query.dart';
import 'package:plezy/media/media_filter.dart';
import 'package:plezy/media/media_hub.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/models/catalog/catalog_item.dart';
import 'package:plezy/ng/tv/explore/ng_hub_grid.dart';
import 'package:plezy/ng/tv/theme/ng_tokens.dart';
import 'package:plezy/screens/hub_detail_screen.dart' show HubFilterSource;

import '../../test_helpers/prefs.dart';
import '../harness/ng_tv_harness.dart';
import '../kit/kit_board.dart' show loadNgFonts;

/// 5.12: the NG hub grid behind the Explore "View all" tile.

MediaItem _movie(int i) => CatalogItem(
  source: CatalogSourceId.trakt,
  kind: MediaKind.movie,
  title: 'Title ${i.toString().padLeft(2, '0')}',
  year: 2000 + i,
  ids: CatalogItemIds(tmdb: i),
).toMediaItem();

MediaHub _hub({bool more = true}) => MediaHub(
  id: 'explore:trakt:watchlist',
  title: 'Watchlist',
  type: 'mixed',
  items: [for (var i = 0; i < 5; i++) _movie(i)],
  more: more,
);

const _genre = LibraryFilter(field: 'genre', values: ['Action']);

HubFilterSource _source(List<List<LibraryFilter>> calls, {List<LibraryFilter> initial = const []}) => HubFilterSource(
  loadFilters: () async => LibraryFilterResult(
    filters: [MediaFilter(filter: 'genre', filterType: 'string', key: '', title: 'Genre', type: 'filter')],
    cachedValues: const {},
  ),
  loadFilterValues: (_) async => const [],
  loadItems: (filters) async {
    calls.add(filters);
    return [for (var i = 0; i < (filters.isEmpty ? 120 : 12); i++) _movie(i)];
  },
  initialFilters: initial,
);

Future<List<MediaItem>> _pump(
  WidgetTester tester, {
  HubFilterSource? source,
  Future<List<MediaItem>> Function()? loadItems,
  List<MediaItem>? opened,
  bool pushed = false,
}) async {
  final log = opened ?? <MediaItem>[];
  final page = NgHubGrid(
    hub: _hub(),
    loadItems: loadItems,
    filterSource: source,
    totalResults: 120,
    onOpen: (context, item) async => log.add(item),
    artworkFor: (item) => ColoredBox(color: NgTokens.tv.placeholder),
  );
  if (!pushed) {
    await pumpNgTv(tester, page);
  } else {
    await pumpNgTv(
      tester,
      Navigator(
        onGenerateRoute: (_) => MaterialPageRoute<void>(
          builder: (context) => TextButton(
            onPressed: () => unawaited(Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page))),
            child: const Text('go'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
  }
  return log;
}

void main() {
  setUpAll(() async {
    LocaleSettings.setLocaleSync(AppLocale.en);
    await loadNgFonts();
  });

  setUp(resetSharedPreferencesForTest);

  testWidgets('title and count, filter and sort chips, the loaded titles as a grid; golden', (tester) async {
    final calls = <List<LibraryFilter>>[];
    await _pump(tester, source: _source(calls));
    await tester.pumpAndSettle();

    expect(find.text('Watchlist'), findsOneWidget);
    expect(find.text(t.ng.titlesCount(count: '120')), findsOneWidget);
    expect(find.byKey(const ValueKey('ng-hub-grid-filters')), findsOneWidget);
    expect(find.byKey(const ValueKey('ng-hub-grid-sort')), findsOneWidget);
    expect(calls, [<LibraryFilter>[]]);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('../goldens/s3c-explore-hub-grid-1200.png'));
  });

  testWidgets('an initial filter shows as a removable chip; OK on it reloads without it', (tester) async {
    final calls = <List<LibraryFilter>>[];
    await _pump(tester, source: _source(calls, initial: const [_genre]));
    await tester.pumpAndSettle();

    expect(calls, [
      [_genre],
    ]);
    expect(find.text('Genre: Action'), findsOneWidget);
    expect(find.text(t.ng.titlesCount(count: '12')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('ng-hub-grid-filter-0')));
    await tester.pumpAndSettle();
    expect(calls.last, isEmpty);
    expect(find.text('Genre: Action'), findsNothing);
    expect(find.text(t.ng.titlesCount(count: '120')), findsOneWidget);
  });

  testWidgets('Down from the chips reaches the grid, arrows move, OK opens the title, Back pops', (tester) async {
    final opened = <MediaItem>[];
    await _pump(tester, loadItems: () async => [for (var i = 0; i < 40; i++) _movie(i)], opened: opened, pushed: true);

    expect(focusedNgKey(tester), NgHubGridKeys.cell(0));
    await pressKey(tester, LogicalKeyboardKey.arrowUp);
    expect(focusedNgKey(tester), isNull);
    await pressKey(tester, LogicalKeyboardKey.arrowDown);
    expect(focusedNgKey(tester), NgHubGridKeys.cell(0));
    await pressKey(tester, LogicalKeyboardKey.arrowRight);
    expect(focusedNgKey(tester), NgHubGridKeys.cell(1));
    await pressKey(tester, LogicalKeyboardKey.arrowLeft);
    await pressKey(tester, LogicalKeyboardKey.arrowLeft);
    expect(focusedNgKey(tester), NgHubGridKeys.cell(0));

    await pressKey(tester, LogicalKeyboardKey.arrowDown);
    final columns = NgTokens.tv.gridColumns;
    expect(focusedNgKey(tester), isNot(NgHubGridKeys.cell(0)));
    await pressKey(tester, LogicalKeyboardKey.select);
    expect(opened, hasLength(1));
    expect(columns, greaterThan(0));

    await pressKey(tester, LogicalKeyboardKey.escape);
    expect(find.byType(NgHubGrid), findsNothing);
  });

  testWidgets('a hub that pages from its own server stays on Keith screen', (tester) async {
    expect(NgHubGrid.canServe(_hub(), loadItems: null, filterSource: null), isFalse);
    expect(NgHubGrid.canServe(_hub(more: false)), isTrue);
    expect(NgHubGrid.canServe(_hub(), loadItems: () async => const []), isTrue);
  });
}
