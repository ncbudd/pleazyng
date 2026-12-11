import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/media_hub.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/models/catalog/catalog_item.dart';
import 'package:plezy/navigation/main_screen_scope.dart';
import 'package:plezy/ng/tv/explore/ng_explore_screen.dart';
import 'package:plezy/ng/tv/theme/ng_tokens.dart';
import 'package:plezy/providers/catalog_sources_provider.dart';
import 'package:plezy/providers/explore_provider.dart';
import 'package:plezy/screens/hub_detail_screen.dart';
import 'package:plezy/services/catalog/catalog_source.dart';

import '../../test_helpers/prefs.dart';
import '../harness/ng_tv_harness.dart';
import '../kit/kit_board.dart' show loadNgFonts;

/// 5.12: Explore rows that Keith gives a loadMore (hub.more) or a filter source end in a "View all" tile that opens
/// Keith's HubDetailScreen.

class _Source implements CatalogSource {
  _Source({required this.rows, this.moreRows = const {}});

  final Map<CatalogRowId, List<CatalogItem>> rows;
  final Set<CatalogRowId> moreRows;
  final WatchlistChangeNotifier _changes = WatchlistChangeNotifier();

  @override
  CatalogSourceId get id => CatalogSourceId.trakt;

  @override
  String get displayName => 'Trakt';

  @override
  List<CatalogRowId> get supportedRows => rows.keys.toList();

  @override
  bool get supportsWatchlist => false;

  @override
  Listenable get watchlistChanges => _changes;

  @override
  Future<CatalogPage> fetchRow(CatalogRowId row, {int page = 1, int limit = 25}) async {
    final items = rows[row] ?? const <CatalogItem>[];
    return CatalogPage(items: items, hasMore: moreRows.contains(row) && page < 2);
  }

  @override
  void dispose() => _changes.dispose();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Sources extends CatalogSourcesProvider {
  _Sources(this._source);

  final CatalogSource _source;

  @override
  List<CatalogSource> get connectedSources => [_source];

  @override
  CatalogSource? get activeSource => _source;
}

class _Actions extends NgExploreActions {
  MediaHub? openedHub;
  bool openedWithLoad = false;

  @override
  Future<void> openHub(
    BuildContext context, {
    required MediaHub hub,
    Future<List<MediaItem>> Function()? loadItems,
    HubFilterSource? filterSource,
    int? totalResults,
  }) async {
    openedHub = hub;
    openedWithLoad = loadItems != null;
  }

  @override
  Future<void> open(BuildContext context, MediaItem item) async {}

  @override
  Future<void> showMenu(BuildContext context, CatalogItem item) async {}

  @override
  void manageMdblistShelves(BuildContext context) {}

  @override
  Widget? artworkFor(MediaItem item) => ColoredBox(color: NgTokens.tv.placeholder);
}

CatalogItem _movie(int id, String title) => CatalogItem(
  source: CatalogSourceId.trakt,
  kind: MediaKind.movie,
  title: title,
  year: 2024,
  ids: CatalogItemIds(tmdb: id),
);

Future<_Actions> _pump(WidgetTester tester) async {
  final actions = _Actions();
  final source = _Source(
    rows: {
      CatalogRowId.trendingMovies: [for (var i = 0; i < 3; i++) _movie(100 + i, 'Trending $i')],
      CatalogRowId.popularMovies: [for (var i = 0; i < 3; i++) _movie(200 + i, 'Popular $i')],
    },
    moreRows: {CatalogRowId.trendingMovies},
  );
  final sources = _Sources(source);
  final explore = ExploreProvider(sources);
  final screenKey = GlobalKey<NgExploreScreenState>();
  await pumpNgTv(
    tester,
    MainScreenFocusScope(
      focusSidebar: () {},
      sideNavigationWidth: NgTokens.tv.railRestWidth,
      child: ColoredBox(
        color: NgTokens.tv.base,
        child: Padding(
          padding: EdgeInsets.only(left: NgTokens.tv.railRestWidth),
          child: NgExploreScreen(
            key: screenKey,
            explore: explore,
            sources: sources,
            actions: actions,
            onSearch: () {},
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
  return actions;
}

void main() {
  setUpAll(() async {
    LocaleSettings.setLocaleSync(AppLocale.en);
    await loadNgFonts();
  });

  setUp(resetSharedPreferencesForTest);

  testWidgets('a row with more ends in a View all tile, the other row has none; OK opens Keith hub page', (
    tester,
  ) async {
    final actions = await _pump(tester);

    expect(find.byKey(const ValueKey('ng-explore-view-all-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('ng-explore-view-all-1')), findsNothing);
    expect(find.text(t.ng.s3c.viewAll), findsOneWidget);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('../goldens/s3c-explore-view-all-1200.png'));

    // Right past the last card reaches the tile; Left goes back to the last card.
    await pressKey(tester, LogicalKeyboardKey.arrowRight);
    await pressKey(tester, LogicalKeyboardKey.arrowRight);
    expect(focusedNgKey(tester), NgExploreKeys.item(0, 2));
    await pressKey(tester, LogicalKeyboardKey.arrowRight);
    expect(focusedNgKey(tester), NgExploreKeys.viewAll(0));
    await pressKey(tester, LogicalKeyboardKey.arrowRight);
    expect(focusedNgKey(tester), NgExploreKeys.viewAll(0));
    await pressKey(tester, LogicalKeyboardKey.arrowLeft);
    expect(focusedNgKey(tester), NgExploreKeys.item(0, 2));
    await pressKey(tester, LogicalKeyboardKey.arrowRight);

    // Down leaves the tile for the next row's last card; Up comes back to the last card of row 0.
    await pressKey(tester, LogicalKeyboardKey.arrowDown);
    expect(focusedNgKey(tester), NgExploreKeys.item(1, 2));
    await pressKey(tester, LogicalKeyboardKey.arrowUp);
    expect(focusedNgKey(tester), NgExploreKeys.item(0, 2));
    await pressKey(tester, LogicalKeyboardKey.arrowRight);

    await pressKey(tester, LogicalKeyboardKey.select);
    await tester.pump(const Duration(milliseconds: 500));
    expect(actions.openedHub?.title, t.explore.rows.trendingMovies);
    expect(actions.openedWithLoad, isTrue);
  });
}
