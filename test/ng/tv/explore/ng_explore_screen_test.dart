import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/ng/tv/explore/ng_catalog_search.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/models/catalog/catalog_item.dart';
import 'package:plezy/models/catalog/catalog_metadata.dart';
import 'package:plezy/navigation/main_screen_scope.dart';
import 'package:plezy/ng/tv/explore/ng_explore_screen.dart';
import 'package:plezy/ng/tv/focus/ng_back_ladder.dart';
import 'package:plezy/ng/tv/home/ng_home_cards.dart';
import 'package:plezy/ng/tv/kit/ng_overlays.dart';
import 'package:plezy/ng/tv/theme/ng_tokens.dart';
import 'package:plezy/providers/catalog_sources_provider.dart';
import 'package:plezy/providers/explore_provider.dart';
import 'package:plezy/services/catalog/catalog_source.dart';

import '../../../test_helpers/prefs.dart';
import '../../harness/ng_tv_harness.dart';

class _FakeCatalogSource implements CatalogSource {
  _FakeCatalogSource({required this.id, required this.displayName, required this.rows, this.totals = const {}});

  @override
  final CatalogSourceId id;

  @override
  final String displayName;

  final Map<CatalogRowId, List<CatalogItem>> rows;
  final Map<CatalogRowId, int> totals;
  final WatchlistChangeNotifier _watchlistChanges = WatchlistChangeNotifier();

  @override
  List<CatalogRowId> get supportedRows => rows.keys.toList();

  @override
  bool get supportsWatchlist => false;

  @override
  Listenable get watchlistChanges => _watchlistChanges;

  @override
  Future<CatalogPage> fetchRow(CatalogRowId row, {int page = 1, int limit = 25}) async {
    final items = rows[row] ?? const <CatalogItem>[];
    return CatalogPage(items: items, totalResults: totals[row]);
  }

  @override
  void dispose() => _watchlistChanges.dispose();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeCatalogSourcesProvider extends CatalogSourcesProvider {
  _FakeCatalogSourcesProvider(this._sources);

  final List<CatalogSource> _sources;
  CatalogSourceId? _activeId;

  @override
  List<CatalogSource> get connectedSources => _sources;

  @override
  CatalogSource? get activeSource {
    for (final source in _sources) {
      if (source.id == _activeId) return source;
    }
    return _sources.isEmpty ? null : _sources.first;
  }

  @override
  Future<void> setActiveSource(CatalogSourceId? id, {void Function()? checkCurrent}) async {
    checkCurrent?.call();
    if (_activeId == id) return;
    _activeId = id;
    notifyListeners();
  }
}

class _FakeExploreActions extends NgExploreActions {
  final List<MediaItem> opened = [];
  final List<CatalogItem> menus = [];

  @override
  Future<void> open(BuildContext context, MediaItem item) async {
    opened.add(item);
  }

  @override
  Future<void> showMenu(BuildContext context, CatalogItem item) async {
    menus.add(item);
  }

  @override
  void manageMdblistShelves(BuildContext context) {}

  @override
  Widget? artworkFor(MediaItem item) => ColoredBox(color: NgTokens.tv.placeholder);
}

CatalogItem _catalogMovie(CatalogSourceId source, int id, String title, {CatalogServerState? serverState}) =>
    CatalogItem(
      source: source,
      kind: MediaKind.movie,
      title: title,
      year: 2024,
      ids: CatalogItemIds(tmdb: id),
      serverState: serverState,
    );

class _Rig {
  _Rig({
    required this.screenKey,
    required this.ladder,
    required this.sources,
    required this.explore,
    required this.actions,
    required this.railFocusCount,
    required this.searchCalls,
    required this.exits,
  });

  final GlobalKey<NgExploreScreenState> screenKey;
  final NgBackLadder ladder;
  final _FakeCatalogSourcesProvider sources;
  final ExploreProvider explore;
  final _FakeExploreActions actions;
  int Function() railFocusCount;
  int Function() searchCalls;
  int Function() exits;
}

Future<_Rig> _pumpExplore(WidgetTester tester, {bool oneSource = false}) async {
  final trakt = _FakeCatalogSource(
    id: CatalogSourceId.trakt,
    displayName: 'Trakt',
    rows: {
      CatalogRowId.trendingMovies: [
        _catalogMovie(CatalogSourceId.trakt, 101, 'Solar Horizon'),
        _catalogMovie(CatalogSourceId.trakt, 102, 'Deep Harbor'),
      ],
      CatalogRowId.watchlist: [
        _catalogMovie(
          CatalogSourceId.trakt,
          201,
          'Orbit Watch',
          serverState: const CatalogServerState(availability4k: CatalogAvailability.available),
        ),
        _catalogMovie(
          CatalogSourceId.trakt,
          202,
          'Copper Valley',
          serverState: const CatalogServerState(availability: CatalogAvailability.available),
        ),
      ],
    },
    totals: {CatalogRowId.watchlist: 23},
  );
  final simkl = _FakeCatalogSource(
    id: CatalogSourceId.simkl,
    displayName: 'Simkl',
    rows: {
      CatalogRowId.popularMovies: [_catalogMovie(CatalogSourceId.simkl, 301, 'Simkl Beacon')],
    },
  );
  final sources = _FakeCatalogSourcesProvider(oneSource ? [trakt] : [trakt, simkl]);
  final explore = ExploreProvider(sources);

  final actions = _FakeExploreActions();
  final screenKey = GlobalKey<NgExploreScreenState>();
  var railCalls = 0;
  var searchCalls = 0;
  var exits = 0;
  final ladder = NgBackLadder(onExit: () => exits++);

  await pumpNgTv(
    tester,
    NgBackLadderScope(
      ladder: ladder,
      child: MainScreenFocusScope(
        focusSidebar: () => railCalls++,
        sideNavigationWidth: NgTokens.tv.railRestWidth,
        child: Padding(
          padding: EdgeInsets.only(left: NgTokens.tv.railRestWidth),
          child: NgExploreScreen(
            key: screenKey,
            explore: explore,
            sources: sources,
            actions: actions,
            onSearch: () => searchCalls++,
            showClock: false,
          ),
        ),
      ),
    ),
  );

  await explore.load();
  await tester.pumpAndSettle();
  screenKey.currentState!.focusActiveTabIfReady();
  await tester.pumpAndSettle();

  return _Rig(
    screenKey: screenKey,
    ladder: ladder,
    sources: sources,
    explore: explore,
    actions: actions,
    railFocusCount: () => railCalls,
    searchCalls: () => searchCalls,
    exits: () => exits,
  );
}

void main() {
  setUp(() {
    resetSharedPreferencesForTest();
  });

  testWidgets('opens on first poster, draws two rows with server badge and note, OK opens detail', (tester) async {
    final rig = await _pumpExplore(tester);

    expect(focusedNgKey(tester), NgExploreKeys.item(0, 0));
    expect(find.textContaining(t.explore.title), findsOneWidget);
    expect(find.textContaining(t.ng.exploreFromSource(source: 'Trakt')), findsOneWidget);
    expect(find.text(t.explore.rows.trendingMovies), findsOneWidget);
    expect(find.textContaining(t.explore.rows.watchlist), findsOneWidget);
    expect(find.text(t.ng.exploreServerNote), findsOneWidget);
    expect(find.byType(NgQualityBadges), findsNWidgets(2));
    expect(find.text('4K'), findsOneWidget);
    expect(find.text(t.ng.exploreOnServer), findsOneWidget);

    await pressKey(tester, LogicalKeyboardKey.select);
    expect(rig.actions.opened.map((e) => e.title), ['Solar Horizon']);
  });

  testWidgets('with one source there is no source button: Up reaches Search, Left goes to the rail', (tester) async {
    final rig = await _pumpExplore(tester, oneSource: true);
    expect(find.byKey(const ValueKey('ng-explore-source-pill')), findsNothing);
    await pressKey(tester, LogicalKeyboardKey.arrowUp);
    expect(focusedNgKey(tester), NgExploreKeys.searchPill);
    await pressKey(tester, LogicalKeyboardKey.arrowLeft);
    expect(rig.railFocusCount(), 1);
    expect(find.byIcon(Icons.swap_horiz), findsNothing);
  });

  testWidgets('the footnote is the last thing in the list, with room of its own', (tester) async {
    await _pumpExplore(tester);
    final note = find.byKey(const ValueKey('ng-explore-footnote'));
    expect(note, findsOneWidget);
    final lastRowTitle = tester.getRect(find.textContaining(t.explore.rows.watchlist));
    expect(
      tester.getTopLeft(note).dy,
      greaterThan(lastRowTitle.bottom + 100),
      reason: 'under the whole last row, not under its title',
    );
  });

  testWidgets('the focused row rests mid-screen, not at the top of the page', (tester) async {
    await _pumpExplore(tester);
    await pressKey(tester, LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(focusedNgKey(tester), NgExploreKeys.item(1, 0));
    final screen = tester.view.physicalSize / tester.view.devicePixelRatio;
    final title = tester.getRect(find.textContaining(t.explore.rows.watchlist));
    expect(title.top, greaterThan(screen.height * .2), reason: 'a deeper row is not pinned to the top');
    expect(title.top, lessThan(screen.height * .6));
  });

  testWidgets('Up reaches source pill, Right reaches Search pill and invokes search, Left reaches rail', (
    tester,
  ) async {
    final rig = await _pumpExplore(tester);

    await pressKey(tester, LogicalKeyboardKey.arrowUp);
    expect(focusedNgKey(tester), NgExploreKeys.sourcePill);

    await pressKey(tester, LogicalKeyboardKey.arrowRight);
    expect(focusedNgKey(tester), NgExploreKeys.searchPill);

    // With a source active the pill asks: Keith's catalog search of that source, or the global search.
    await pressKey(tester, LogicalKeyboardKey.select);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Search Trakt'), findsWidgets);
    await tester.tap(find.text('Search all your libraries and requests').first);
    await tester.pump(const Duration(milliseconds: 400));
    expect(rig.searchCalls(), 1);

    await tester.pump(const Duration(milliseconds: 400));
    await pressKey(tester, LogicalKeyboardKey.arrowLeft);
    expect(focusedNgKey(tester), NgExploreKeys.sourcePill);

    await pressKey(tester, LogicalKeyboardKey.arrowLeft);
    expect(rig.railFocusCount(), 1);

    await pressKey(tester, LogicalKeyboardKey.arrowDown);
    expect(focusedNgKey(tester), NgExploreKeys.item(0, 0));

    await pressKey(tester, LogicalKeyboardKey.arrowDown);
    expect(focusedNgKey(tester), NgExploreKeys.item(1, 0));

    await pressKey(tester, LogicalKeyboardKey.arrowLeft);
    expect(rig.railFocusCount(), 2);
  });

  testWidgets('OK on source pill opens picker sheet and switches active source', (tester) async {
    final rig = await _pumpExplore(tester);

    await pressKey(tester, LogicalKeyboardKey.arrowUp);
    expect(focusedNgKey(tester), NgExploreKeys.sourcePill);

    await pressKey(tester, LogicalKeyboardKey.select);
    expect(find.byType(NgSheetFrame), findsOneWidget);
    expect(find.text(t.explore.selectSource), findsOneWidget);
    expect(find.text('Simkl'), findsOneWidget);

    await pressKey(tester, LogicalKeyboardKey.arrowDown);
    await pressKey(tester, LogicalKeyboardKey.select);

    expect(find.byType(NgSheetFrame), findsNothing);
    expect(rig.sources.activeSource?.id, CatalogSourceId.simkl);
    expect(find.text(t.explore.rows.popularMovies), findsOneWidget);
    expect(focusedNgKey(tester), NgExploreKeys.sourcePill);
  });

  testWidgets('Back ladder closes picker first, returns to first poster from pills, and exits at root', (tester) async {
    final rig = await _pumpExplore(tester);

    // Picker open: Back closes it without changing source and restores sourcePill focus.
    await pressKey(tester, LogicalKeyboardKey.arrowUp);
    await pressKey(tester, LogicalKeyboardKey.select);
    expect(find.byType(NgSheetFrame), findsOneWidget);

    await pressKey(tester, LogicalKeyboardKey.escape);
    expect(find.byType(NgSheetFrame), findsNothing);
    expect(rig.sources.activeSource?.id, CatalogSourceId.trakt);
    expect(focusedNgKey(tester), NgExploreKeys.sourcePill);

    // Back from the pills does not drop to a poster: it goes on toward the rail (here the shell's exit handling).
    expect(rig.ladder.handleBack(), NgBackOutcome.exitArmed);
    expect(focusedNgKey(tester), NgExploreKeys.sourcePill);
    // From a moved poster Back returns to the first poster first.
    await pressKey(tester, LogicalKeyboardKey.arrowDown);
    await pressKey(tester, LogicalKeyboardKey.arrowDown);
    expect(rig.ladder.handleBack(), NgBackOutcome.handled);
    await tester.pumpAndSettle();
    expect(focusedNgKey(tester), NgExploreKeys.item(0, 0));

    // At the first poster, Back falls through to the shell's exit/goHome handling.
    expect(rig.ladder.handleBack(), NgBackOutcome.exitArmed);
    expect(rig.ladder.handleBack(), NgBackOutcome.exit);
    expect(rig.exits(), 1);
  });

  testWidgets('the Search pill offers the active source\'s catalog search (Keith\'s screen)', (tester) async {
    await _pumpExplore(tester);
    await pressKey(tester, LogicalKeyboardKey.arrowUp);
    await pressKey(tester, LogicalKeyboardKey.arrowRight);
    await pressKey(tester, LogicalKeyboardKey.select);
    await tester.pump(const Duration(milliseconds: 400));
    // The choice opens as the right-hand sheet, like the source picker.
    expect(
      tester.getCenter(find.text('Search all your libraries and requests')).dx,
      greaterThan(tester.view.physicalSize.width / tester.view.devicePixelRatio * .75),
    );
    await pressKey(tester, LogicalKeyboardKey.select);
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byType(NgCatalogSearchScreen), findsOneWidget);
  });
}
