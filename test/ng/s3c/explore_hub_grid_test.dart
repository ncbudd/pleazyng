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
import 'package:plezy/ng/tv/focus/ng_focus_scope.dart';
import 'package:plezy/ng/tv/library/ng_library_grid.dart';
import 'package:plezy/ng/tv/onboarding/ng_onb_page.dart' show NgClock;
import 'package:plezy/ng/tv/theme/ng_tokens.dart';
import 'package:plezy/screens/hub_detail_screen.dart' show HubFilterSource;

import '../../test_helpers/prefs.dart';
import '../harness/ng_tv_harness.dart';
import '../kit/kit_board.dart' show loadNgFonts;
import 's3c_board.dart';

/// 5.12: the NG hub grid behind the Explore "View all" tile.

MediaItem _movie(int i) => CatalogItem(
  source: CatalogSourceId.trakt,
  kind: MediaKind.movie,
  title: 'Title ${i.toString().padLeft(2, '0')}',
  year: 2000 + i,
  ids: CatalogItemIds(tmdb: i),
).toMediaItem();

MediaHub _hub({bool more = true, int items = 5}) => MediaHub(
  id: 'explore:trakt:watchlist',
  title: 'Watchlist',
  type: 'mixed',
  items: [for (var i = 0; i < items; i++) _movie(i)],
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
  MediaHub? hub,
}) async {
  final log = opened ?? <MediaItem>[];
  final page = NgHubGrid(
    hub: hub ?? _hub(),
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
    NgClock.debugNow = () => DateTime(2026, 12, 10, 20, 55);
  });
  tearDownAll(() => NgClock.debugNow = null);

  setUp(resetSharedPreferencesForTest);

  testWidgets('Home View all: each card is wrapped by his menu and a change reloads the hub', (tester) async {
    var loads = 0;
    VoidCallback? reload;
    final wrapped = <String>[];
    await pumpNgTv(
      tester,
      NgHubGrid(
        hub: _hub(),
        loadItems: () async {
          loads++;
          return [for (var i = 0; i < 4; i++) _movie(i)];
        },
        openMenuOnHold: true,
        onOpen: (context, item) async {},
        artworkFor: (item) => ColoredBox(color: NgTokens.tv.placeholder),
        decorate: (context, item, card, r) {
          reload = r.reload;
          wrapped.add(item.title ?? '');
          return KeyedSubtree(key: ValueKey('wrap-${item.title}'), child: card);
        },
      ),
    );
    await tester.pumpAndSettle();
    expect(loads, 1);
    expect(find.byKey(const ValueKey('wrap-Title 00')), findsOneWidget);
    expect(wrapped.toSet().length, greaterThanOrEqualTo(4));
    reload!();
    await tester.pumpAndSettle();
    expect(loads, 2);
  });

  testWidgets('title and count, filter and sort chips, the loaded titles as a grid; golden', (tester) async {
    final calls = <List<LibraryFilter>>[];
    await _pump(tester, source: _source(calls));
    await tester.pumpAndSettle();

    expect(find.text('Watchlist'), findsOneWidget);
    expect(find.text(t.ng.titlesCount(count: '120')), findsOneWidget);
    expect(find.byKey(const ValueKey('ng-hub-grid-filters')), findsOneWidget);
    expect(find.byKey(const ValueKey('ng-hub-grid-sort')), findsOneWidget);
    expect(calls, [<LibraryFilter>[]]);
    expect(find.byType(NgClock), findsOneWidget);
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

  testWidgets('Right at the end of a grid row holds: it never wraps to the first card of the next row', (tester) async {
    await _pump(tester, loadItems: () async => [for (var i = 0; i < 40; i++) _movie(i)], pushed: true);
    final columns = NgTitleGrid.columnsFor(
      tester.element(find.byType(NgTitleGrid)),
      rightInset: NgTokens.of(tester.element(find.byType(NgTitleGrid))).contentRightInset,
    );
    for (var i = 0; i < columns + 4; i++) {
      await pressKey(tester, LogicalKeyboardKey.arrowRight);
    }
    expect(
      focusedNgKey(tester),
      NgHubGridKeys.cell(columns - 1),
      reason: 'the last card of the first row, not cell $columns',
    );
  });

  testWidgets('focus lands on the first card once a slow load brings the titles, and after a sort', (tester) async {
    final gate = Completer<List<MediaItem>>();
    await _pump(tester, hub: _hub(items: 0), loadItems: () => gate.future, pushed: true);
    // Nothing to focus while the load runs.
    expect(focusedNgKey(tester), isNull);
    await tester.pump(const Duration(seconds: 3));
    expect(focusedNgKey(tester), isNull);

    gate.complete([for (var i = 0; i < 40; i++) _movie(i)]);
    await tester.pump(const Duration(milliseconds: 400));
    expect(focusedNgKey(tester), NgHubGridKeys.cell(0));

    // A sort reloads the view: focus goes back to the first card.
    await tester.tap(find.byKey(const ValueKey('ng-hub-grid-sort')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(t.hubDetail.releaseYear));
    await tester.pump(const Duration(milliseconds: 600));
    expect(focusedNgKey(tester), NgHubGridKeys.cell(0));
  });

  testWidgets(
    'on the real path (pushed on the root navigator, no shell focus scope) the page owns one and focuses card 0',
    (tester) async {
      final gate = Completer<List<MediaItem>>();
      final page = NgHubGrid(
        hub: _hub(items: 0),
        loadItems: () => gate.future,
        totalResults: 120,
        onOpen: (context, item) async {},
        artworkFor: (item) => ColoredBox(color: NgTokens.tv.placeholder),
      );
      await pumpCanvas(
        tester,
        Navigator(
          onGenerateRoute: (_) => MaterialPageRoute<void>(
            builder: (context) => TextButton(
              onPressed: () => unawaited(Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page))),
              child: const Text('go'),
            ),
          ),
        ),
        canvas: tvCanvas,
      );
      // Nothing above the route holds a focus scope (the root navigator is a sibling of the shell): the page brings its own.
      expect(NgFocusScope.maybeOf(tester.element(find.text('go'))), isNull);
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();

      gate.complete([for (var i = 0; i < 40; i++) _movie(i)]);
      await tester.pump(const Duration(milliseconds: 400));
      final scope = NgFocusScope.of(tester.element(find.byType(NgTitleGrid)));
      expect(scope.focusedKey, NgHubGridKeys.cell(0));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('the grid takes every column that fits before the right margin; the clock is top right', (tester) async {
    await _pump(tester, loadItems: () async => [for (var i = 0; i < 60; i++) _movie(i)]);
    await tester.pumpAndSettle();
    final context = tester.element(find.byType(NgHubGrid));
    final tokens = NgTokens.of(context);
    final columns = NgTitleGrid.columnsFor(context, rightInset: tokens.contentRightInset);
    expect(columns, greaterThanOrEqualTo(NgTitleGrid.columnsFor(context)));
    final node = NgFocusScope.of(context).nodeFor(NgHubGridKeys.cell(columns - 1))!;
    final width = tester.view.physicalSize.width / tester.view.devicePixelRatio;
    final right = node.rect.right;
    expect(right, closeTo(width - tokens.contentRightInset, 2));
    expect(right, greaterThan(width - tokens.contentRightInset - NgTitleGrid.columnPitch(tokens)));
    expect(tester.getTopRight(find.byType(NgClock)).dx, closeTo(width - 48, 1));
  });

  testWidgets('a hub that pages from its own server stays on Keith screen', (tester) async {
    expect(NgHubGrid.canServe(_hub(), loadItems: null, filterSource: null), isFalse);
    expect(NgHubGrid.canServe(_hub(more: false)), isTrue);
    expect(NgHubGrid.canServe(_hub(), loadItems: () async => const []), isTrue);
  });
}
