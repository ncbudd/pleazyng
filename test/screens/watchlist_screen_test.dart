import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:plezy/providers/watch_state_store.dart';
import 'package:plezy/utils/watch_state_notifier.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/models/catalog/catalog_item.dart';
import 'package:plezy/navigation/ui_hooks.dart';
import 'package:plezy/ng/tv/detail/ng_title_shortcuts.dart';
import 'package:plezy/ng/tv/library/ng_sources_page.dart';
import 'package:plezy/ng/tv/library/ng_watchlist_page.dart';
import 'package:plezy/profiles/active_profile_provider.dart';
import 'package:plezy/providers/catalog_sources_provider.dart';
import 'package:plezy/providers/watchlist_feed.dart';
import 'package:plezy/screens/watchlist_screen.dart';
import 'package:plezy/services/catalog/catalog_source.dart';
import 'package:plezy/services/local_watchlist.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/widgets/local_watchlist_action.dart';
import 'package:provider/provider.dart';

import '../test_helpers/prefs.dart';

CatalogItem _movie(int id) => CatalogItem(
  source: CatalogSourceId.trakt,
  kind: MediaKind.movie,
  title: 'Movie $id',
  ids: CatalogItemIds(trakt: id),
);

class _Source implements CatalogSource {
  @override
  final id = CatalogSourceId.trakt;
  @override
  String get displayName => 'Trakt';
  @override
  final WatchlistChangeNotifier watchlistChanges = WatchlistChangeNotifier();
  final pages = <int>[];
  final removed = <int?>[];
  Future<CatalogPage> Function(int) fetch = (page) async => CatalogPage(items: [_movie(page)]);
  @override
  Future<CatalogPage> fetchRow(CatalogRowId row, {int page = 1, int limit = 25}) {
    expect(row, CatalogRowId.watchlist);
    pages.add(page);
    return fetch(page);
  }

  @override
  Future<void> removeFromWatchlist(MediaKind kind, CatalogItemIds ids) async {
    removed.add(ids.trakt);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Sources extends CatalogSourcesProvider {
  _Sources(this.source);
  final _Source source;
  @override
  List<CatalogSource> get watchlistCapableSources => [source];
}

class _Profile extends ChangeNotifier implements ActiveProfileProvider {
  @override
  String activeId = 'alice';
  @override
  bool get isBinding => false;
  @override
  bool get lastBindingSucceeded => true;

  void switchTo(String id) {
    activeId = id;
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late SettingsService settings;
  late _Source source;
  late _Profile profile;
  setUp(() async {
    resetSharedPreferencesForTest();
    settings = await SettingsService.getInstance();
    source = _Source();
    profile = _Profile();
  });

  test('retry keeps previous results, refresh preserves pages and repeated pages stop', () async {
    final feed = WatchlistFeed(source);
    addTearDown(feed.dispose);
    source.fetch = (page) async => CatalogPage(items: [_movie(page.clamp(1, 2))], hasMore: true);
    await feed.refresh();
    final success = source.fetch;
    source.fetch = (_) async => throw StateError('offline');
    await feed.loadMore();
    expect(feed.failed, isTrue);
    expect(feed.items, hasLength(1));
    source.fetch = success;
    await feed.retry();
    expect(feed.items, hasLength(2));
    await feed.refresh();
    expect(source.pages, [1, 2, 2, 1, 2]);
    await feed.loadMore();
    expect(feed.hasMore, isFalse);
    expect(feed.items, hasLength(2));
  });

  test('filtering can reach later pages without loading while the tab is hidden', () async {
    final feed = WatchlistFeed(source);
    addTearDown(feed.dispose);
    source.fetch = (page) async => CatalogPage(items: [_movie(page)], hasMore: page < 3);
    await feed.refresh();
    feed.setVisible(false);
    feed.setAllPages(true);
    expect(source.pages, [1]);
    feed.setVisible(true);
    await Future<void>.delayed(Duration.zero);
    expect(source.pages, [1, 2, 3]);
    expect(feed.items.last.title, 'Movie 3');
  });

  test('a stale refresh cannot replace newer results or notify after disposal', () async {
    final feed = WatchlistFeed(source);
    final pending = Completer<CatalogPage>();
    source.fetch = (_) => pending.future;
    final stale = feed.refresh();
    source.fetch = (_) async => CatalogPage(items: [_movie(4)]);
    await feed.refresh();
    pending.complete(CatalogPage(items: [_movie(3)]));
    await stale;
    expect(feed.items.single.title, 'Movie 4');
    feed.setVisible(false);
    source.watchlistChanges.notify();
    expect(source.pages, hasLength(2));
    feed.setVisible(true);
    expect(source.pages, hasLength(3));
    feed.dispose();
    source.watchlistChanges.notify();
    await Future<void>.delayed(Duration.zero);
  });

  final movie = MediaItem(
    id: '5',
    backend: MediaBackend.plex,
    kind: MediaKind.movie,
    serverId: 'home',
    title: 'Local film',
  );
  Widget app({required bool offline, bool wide = false}) => TranslationProvider(
    child: MultiProvider(
      providers: [
        ChangeNotifierProvider<ActiveProfileProvider>.value(value: profile),
        ChangeNotifierProvider<CatalogSourcesProvider>(create: (_) => _Sources(source)),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              if (wide)
                NgWatchlistButton(item: movie, height: 40)
              else
                LocalWatchlistAction(
                  item: movie,
                  builder: (saved, toggle) => TextButton(onPressed: toggle, child: Text(saved ? 'Saved' : 'Save')),
                ),
              Expanded(
                child: WatchlistScreen(offline: offline, wide: wide),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  testWidgets('a saved library poster follows watched events independently of its bookmark', (tester) async {
    final store = WatchStateStore();
    addTearDown(store.dispose);
    final list = LocalWatchlist(profile.activeId, settings);
    await list.setSaved(movie, saved: true, current: () => true);
    await tester.pumpWidget(ChangeNotifierProvider.value(value: store, child: app(offline: true)));
    await tester.pumpAndSettle();
    final card = find.descendant(of: find.byType(Card), matching: find.byIcon(Symbols.check_rounded));
    expect(card, findsNothing);
    WatchStateNotifier().notifyWatched(item: movie);
    await tester.pumpAndSettle();
    expect(card, findsOneWidget);
    expect(find.byTooltip(localWatchlistLabel(true)), findsOneWidget);
    WatchStateNotifier().notifyWatched(item: movie, isNowWatched: false);
    await tester.pumpAndSettle();
    expect(card, findsNothing);
    expect(list.contains(movie), isTrue);
  });

  testWidgets('phone saves offline, switches profiles, cancels and confirms removal', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(app(offline: true));
    expect(find.text(t.explore.emptyTitle), findsOneWidget);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Local film'), findsOneWidget);
    expect(find.text('Saved'), findsOneWidget);
    profile.switchTo('bob');
    await tester.pumpAndSettle();
    expect(find.text('Local film'), findsNothing);
    profile.switchTo('alice');
    await tester.pumpAndSettle();
    final bookmark = find.byTooltip(localWatchlistLabel(true));
    await tester.tap(bookmark);
    await tester.pumpAndSettle();
    await tester.tap(find.text(t.common.cancel));
    await tester.pumpAndSettle();
    expect(find.text('Local film'), findsOneWidget);
    await tester.tap(bookmark);
    await tester.pumpAndSettle();
    await tester.tap(find.text(t.explore.removeFromWatchlist).last);
    await tester.pumpAndSettle();
    expect(find.text('Local film'), findsNothing);
    expect(find.text('Save'), findsOneWidget);
    expect(source.pages, isEmpty);
  });

  testWidgets('the TV title button reflects the device list without writing to a tracker', (tester) async {
    await tester.pumpWidget(app(offline: false, wide: true));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(localWatchlistLabel(false)));
    await tester.pumpAndSettle();
    expect(find.text(t.ng.s3c.detail.inWatchlist), findsOneWidget);
    expect(find.text('Local film'), findsOneWidget);
    await tester.tap(find.text(t.ng.s3c.detail.inWatchlist));
    await tester.pumpAndSettle();
    expect(find.text('Local film'), findsNothing);
    expect(source.removed, isEmpty);
  });

  testWidgets('search finds a title on a later page and clears back to the complete list', (tester) async {
    source.fetch = (page) async => CatalogPage(items: [_movie(page)], hasMore: page < 2);
    await tester.pumpWidget(app(offline: false));
    await tester.pumpAndSettle();
    expect(source.pages, [1]);
    await tester.tap(find.byTooltip(t.common.search));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'movie 2');
    await tester.tap(find.text(t.common.search).last);
    await tester.pumpAndSettle();
    expect(find.text('Movie 2'), findsOneWidget);
    expect(find.text('Movie 1'), findsNothing);
    await tester.tap(find.byType(InputChip).first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '');
    await tester.tap(find.text(t.common.search).last);
    await tester.pumpAndSettle();
    expect(find.text('Movie 1'), findsOneWidget);
    expect(find.text('Movie 2'), findsOneWidget);
  });

  testWidgets('removing a connected entry leaves the same local movie alone', (tester) async {
    final list = LocalWatchlist('alice', settings);
    await list.setSaved(_movie(1).toMediaItem(), saved: true, current: () => true);
    await tester.pumpWidget(app(offline: false, wide: true));
    await tester.pumpAndSettle();
    expect(find.text('Movie 1'), findsNWidgets(2));
    await tester.tap(find.byTooltip('${t.explore.removeFromWatchlist} · Trakt'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(t.explore.removeFromWatchlist).last);
    await tester.pumpAndSettle();
    expect(source.removed, [1]);
    expect(list.entries.value, hasLength(1));
    expect(find.text('Movie 1'), findsOneWidget);
  });

  testWidgets('the TV page draws a poster per entry and its menu removes the entry from its own list', (tester) async {
    UiHooks.tvScreens = const TvScreenHooks(watchlist: ngWatchlistPage);
    addTearDown(() => UiHooks.tvScreens = null);
    final list = LocalWatchlist('alice', settings);
    await list.setSaved(_movie(1).toMediaItem(), saved: true, current: () => true);
    await tester.pumpWidget(app(offline: false, wide: true));
    await tester.pumpAndSettle();
    final posters = tester.widgetList<NgSourceCard>(find.byType(NgSourceCard)).toList();
    expect(posters, hasLength(2));
    expect(find.byType(Card), findsNothing);
    expect(find.byType(InputChip), findsNothing);
    final label = '${t.explore.removeFromWatchlist} · Trakt';
    posters.firstWhere((poster) => poster.subtitle!.contains('Trakt')).onMenu!();
    await tester.pumpAndSettle();
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
    await tester.tap(find.text(t.explore.removeFromWatchlist).last);
    await tester.pumpAndSettle();
    expect(source.removed, [1]);
    expect(list.entries.value, hasLength(1));
    expect(find.byType(NgSourceCard), findsOneWidget);
  });
}
