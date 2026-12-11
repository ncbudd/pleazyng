import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/ids.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/media_library.dart';
import 'package:plezy/media/media_person.dart';
import 'package:plezy/ng/core/search/global_search.dart';
import 'package:plezy/ng/core/memory/ng_memory_store.dart';
import 'package:plezy/ng/tv/focus/ng_back_ladder.dart';
import 'package:plezy/ng/tv/focus/ng_focus_controller.dart';
import 'package:plezy/ng/tv/focus/ng_focus_key.dart';
import 'package:plezy/ng/tv/focus/ng_focus_scope.dart';
import 'package:plezy/ng/tv/library/ng_library_actions.dart';
import 'package:plezy/ng/tv/search/ng_global_search.dart';
import 'package:plezy/ng/tv/theme/ng_tokens.dart';
import 'package:plezy/utils/platform_detector.dart';

import '../../test_helpers/media_items.dart';
import '../../test_helpers/prefs.dart';
import '../kit/kit_board.dart' show loadNgFonts;
import '../s3c/s3c_board.dart';

MediaItem _movie(String id, String title, {int year = 2009}) => testMediaItem(
  id: id,
  kind: MediaKind.movie,
  title: title,
  year: year,
  guid: 'plex://movie/$id',
  serverId: 'tower',
  libraryId: '1',
);

MediaItem _show(String id, String title) => testMediaItem(
  id: id,
  kind: MediaKind.show,
  title: title,
  year: 2005,
  guid: 'plex://show/$id',
  serverId: 'tower',
  libraryId: '2',
);

/// A title only Seerr knows (no server holds it).
MediaItem _requestable(String id, String title) => testMediaItem(
  id: 'seerr-$id',
  kind: MediaKind.movie,
  title: title,
  year: 2024,
  guid: 'tmdb://$id',
  serverId: 'seerr',
  libraryId: 'seerr',
);

MediaPerson _person(String id, String name, {PersonCredit? credit = PersonCredit.actor}) => MediaPerson(
  id: id,
  name: name,
  credit: credit,
  backend: MediaBackend.plex,
  serverId: ServerId('tower'),
  serverName: 'Tower',
);

class _Source implements NgSearchSource, NgSearchExtras {
  _Source({this.titles = const [], this.peopleList = const [], this.requestableTitles});

  final List<MediaItem> titles;
  final List<MediaPerson> peopleList;
  final List<MediaItem>? requestableTitles;
  final queries = <String>[];

  @override
  Future<List<MediaItem>> search(String query) async {
    queries.add(query);
    return titles;
  }

  @override
  Future<List<MediaPerson>> people(String query) async => peopleList;

  @override
  Future<List<MediaItem>?> requestable(String query) async => requestableTitles;
}

class _Actions implements NgLibraryActions {
  final opened = <Object>[];
  final played = <MediaItem>[];

  @override
  void open(BuildContext context, Object item) => opened.add(item);

  @override
  void play(BuildContext context, MediaItem item) => played.add(item);

  @override
  void showMenu(BuildContext focusContext) {}

  @override
  Widget decorate(
    BuildContext context,
    MediaItem item,
    Widget child, {
    bool continueWatching = false,
    VoidCallback? onChanged,
  }) => child;

  @override
  Widget? artworkFor(MediaItem item) => ColoredBox(color: NgTokens.tv.placeholder);

  @override
  Future<bool> markWatched(BuildContext context, List<MediaItem> items, {required bool watched}) async => true;

  @override
  void manageLibraries(BuildContext context) {}

  @override
  void karaoke(BuildContext context) {}

  @override
  void findNext(BuildContext context, String libraryGlobalKey) {}

  @override
  void filesAndFolders(BuildContext context) {}

  @override
  Future<void> playRandom(BuildContext context, MediaLibrary library) async {}

  @override
  bool canShuffle(MediaLibrary library) => false;

  @override
  Future<void> shuffle(BuildContext context, MediaLibrary library) async {}
}

class _Rig {
  _Rig(this.screen, this.actions, this.people, this.menus, this.requests);

  final GlobalKey<NgGlobalSearchScreenState> screen;
  final _Actions actions;
  final List<MediaPerson> people;
  final List<MediaItem> menus;
  final List<String> requests;
}

Future<_Rig> _pump(WidgetTester tester, NgSearchSource source, {bool canRequest = false, bool golden = false}) async {
  await TvDetectionService.getInstance();
  TvDetectionService.setForceTVSync(true);
  PlatformDetector.debugSetIsDesktopOSOverride(false);
  addTearDown(() {
    TvDetectionService.setForceTVSync(false);
    PlatformDetector.debugSetIsDesktopOSOverride(null);
  });
  final memory = NgRouteMemory();
  final controller = NgFocusController(memory: memory);
  addTearDown(controller.dispose);
  final screen = GlobalKey<NgGlobalSearchScreenState>();
  final actions = _Actions();
  final people = <MediaPerson>[];
  final menus = <MediaItem>[];
  final requests = <String>[];
  final tokens = NgTokens.tv;
  final page = NgFocusScope(
    memory: memory,
    controller: controller,
    child: NgBackLadderScope(
      ladder: NgBackLadder(onExit: () {}),
      child: Material(
        color: tokens.base,
        child: Padding(
          padding: EdgeInsets.only(left: tokens.railRestWidth),
          child: NgGlobalSearchScreen(
            key: screen,
            source: source,
            actions: actions,
            canRequest: canRequest,
            onRequest: requests.add,
            onOpenPerson: (_, person) => people.add(person),
            onCatalogMenu: (_, item) => menus.add(item),
            artworkForPerson: (_) => ColoredBox(color: tokens.placeholder),
            showClock: false,
            debounce: Duration.zero,
          ),
        ),
      ),
    ),
  );
  await pumpCanvas(tester, page, canvas: tvCanvas, golden: golden);
  focusController = controller;
  screen.currentState!.focusFirst();
  await tester.pumpAndSettle();
  return _Rig(screen, actions, people, menus, requests);
}

NgFocusController? focusController;

NgFocusKey? _focused() => focusController?.focusedKey;

Future<void> _press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  setUpAll(loadNgFonts);
  setUp(() {
    resetSharedPreferencesForTest();
    ngResetGlobalSearchRecents();
  });

  testWidgets('people join the results: a People row of round photos with the credit, and a People tab', (
    tester,
  ) async {
    final source = _Source(
      titles: [_movie('m1', 'Avatar'), _show('s1', 'Avatar: The Last Airbender')],
      peopleList: [
        _person('p1', 'Sam Worthington'),
        _person('p2', 'James Cameron', credit: PersonCredit.director),
      ],
    );
    final rig = await _pump(tester, source);
    rig.screen.currentState!.searchFor('av');
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('ng-search-section-people')), findsOneWidget);
    expect(find.text('Sam Worthington'), findsOneWidget);
    expect(find.text(t.explore.creditRole.actor), findsOneWidget);
    expect(find.text(t.explore.creditRole.director), findsOneWidget);
    // Tabs: All 4, Movies 1, TV Shows 1, People 2.
    expect(find.byKey(const ValueKey('ng-search-tab-people')), findsOneWidget);
    expect(rig.screen.currentState!.search.total, 4);

    // The People tab is the People row alone, opened with OK.
    focusController!.focus(NgGlobalSearchKeys.tab(NgSearchKind.people));
    await tester.pumpAndSettle();
    expect(rig.screen.currentState!.tab, NgSearchKind.people);
    expect(find.byKey(const ValueKey('ng-search-section-movies')), findsNothing);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    expect(_focused(), NgGlobalSearchKeys.result(NgSearchKind.people, 0));
    await _press(tester, LogicalKeyboardKey.arrowRight);
    expect(_focused(), NgGlobalSearchKeys.result(NgSearchKind.people, 1));
    await _press(tester, LogicalKeyboardKey.select);
    expect(rig.people.single.name, 'James Cameron');
    // Up returns to the tab it came from.
    await _press(tester, LogicalKeyboardKey.arrowUp);
    expect(_focused(), NgGlobalSearchKeys.tab(NgSearchKind.people));
  });

  testWidgets('All: Down from the shows row reaches People; OK on a person opens that person', (tester) async {
    final source = _Source(titles: [_movie('m1', 'Avatar')], peopleList: [_person('p1', 'Sam Worthington')]);
    final rig = await _pump(tester, source);
    rig.screen.currentState!.searchFor('av');
    await tester.pumpAndSettle();
    focusController!.focus(NgGlobalSearchKeys.result(NgSearchKind.movies, 0));
    await tester.pump();
    await _press(tester, LogicalKeyboardKey.arrowDown);
    expect(_focused(), NgGlobalSearchKeys.result(NgSearchKind.people, 0));
    await _press(tester, LogicalKeyboardKey.select);
    expect(rig.people.single.id, 'p1');
    expect(rig.actions.opened, isEmpty);
  });

  testWidgets('Seerr titles show as "Not in your library"; OK opens, Hold OK opens the catalog menu, no Play', (
    tester,
  ) async {
    final source = _Source(titles: [_movie('m1', 'Avatar')], requestableTitles: [_requestable('99', 'Avatar 4')]);
    final rig = await _pump(tester, source, canRequest: true);
    rig.screen.currentState!.searchFor('av');
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('ng-search-section-requestable')), findsOneWidget);
    expect(find.textContaining(t.explore.notInLibrary, findRichText: true), findsWidgets);
    focusController!.focus(NgGlobalSearchKeys.result(NgSearchKind.requestable, 0));
    await tester.pump();
    await _press(tester, LogicalKeyboardKey.mediaPlay);
    expect(rig.actions.played, isEmpty);
    await _press(tester, LogicalKeyboardKey.contextMenu);
    expect(rig.menus.single.title, 'Avatar 4');
    await _press(tester, LogicalKeyboardKey.select);
    expect((rig.actions.opened.single as MediaItem).title, 'Avatar 4');

    // Its own tab is a poster grid of the same titles.
    focusController!.focus(NgGlobalSearchKeys.tab(NgSearchKind.requestable));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ng-search-grid-requestable')), findsOneWidget);
  });

  testWidgets('without Seerr there is no Not-in-your-library row or tab; a failing extra never fails the search', (
    tester,
  ) async {
    final source = _Source(titles: [_movie('m1', 'Avatar')]);
    final rig = await _pump(tester, source);
    rig.screen.currentState!.searchFor('av');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ng-search-section-requestable')), findsNothing);
    expect(find.byKey(const ValueKey('ng-search-tab-requestable')), findsNothing);
    expect(find.byKey(const ValueKey('ng-search-tab-people')), findsNothing);
    expect(rig.screen.currentState!.search.failed, isFalse);
  });

  testWidgets('search chips: the tabs filter by type and count each type', (tester) async {
    final source = _Source(
      titles: [_movie('m1', 'Avatar'), _movie('m2', 'Avatar 2', year: 2022), _show('s1', 'Avatar: The Last Airbender')],
      peopleList: [_person('p1', 'Sam Worthington')],
      requestableTitles: [_requestable('99', 'Avatar 4')],
    );
    final rig = await _pump(tester, source, canRequest: true);
    rig.screen.currentState!.searchFor('av');
    await tester.pumpAndSettle();
    final s = rig.screen.currentState!.search;
    expect(
      [
        s.count(NgSearchKind.movies),
        s.count(NgSearchKind.shows),
        s.count(NgSearchKind.people),
        s.count(NgSearchKind.requestable),
      ],
      [2, 1, 1, 1],
    );
    expect(s.total, 5);
    for (final tab in ['all', 'movies', 'shows', 'people', 'requestable']) {
      expect(find.byKey(ValueKey('ng-search-tab-$tab')), findsOneWidget, reason: tab);
    }
  });

  testWidgets('golden: search with people and Not in your library (1200)', (tester) async {
    final source = _Source(
      titles: [
        _movie('m1', 'Avatar'),
        _movie('m2', 'Avatar: The Way of Water', year: 2022),
        _show('s1', 'Avatar: The Last Airbender'),
      ],
      peopleList: [
        _person('p1', 'Sam Worthington'),
        _person('p2', 'James Cameron', credit: PersonCredit.director),
        _person('p3', 'Zoe Saldana'),
        _person('p4', 'Sigourney Weaver'),
      ],
      requestableTitles: [_requestable('99', 'Avatar 4'), _requestable('98', 'Avatar 5')],
    );
    final rig = await _pump(tester, source, canRequest: true, golden: true);
    rig.screen.currentState!.searchFor('avatar');
    await tester.pumpAndSettle();
    focusController!.focus(NgGlobalSearchKeys.result(NgSearchKind.shows, 0));
    await tester.pumpAndSettle();
    await _press(tester, LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    await expectCanvas('sea-people-requestable-1200');
  });

  testWidgets('golden: the People tab (1200)', (tester) async {
    final source = _Source(
      titles: [_movie('m1', 'Avatar')],
      peopleList: [
        _person('p1', 'Sam Worthington'),
        _person('p2', 'James Cameron', credit: PersonCredit.director),
        _person('p3', 'Zoe Saldana'),
      ],
    );
    final rig = await _pump(tester, source, golden: true);
    rig.screen.currentState!.searchFor('avatar');
    await tester.pumpAndSettle();
    focusController!.focus(NgGlobalSearchKeys.tab(NgSearchKind.people));
    await tester.pumpAndSettle();
    await _press(tester, LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    await expectCanvas('sea-people-tab-1200');
  });

  testWidgets('golden: the Not in your library tab (1200)', (tester) async {
    final source = _Source(
      titles: [_movie('m1', 'Avatar')],
      requestableTitles: [
        _requestable('99', 'Avatar 4'),
        _requestable('98', 'Avatar 5'),
        _requestable('97', 'Avatar 6'),
      ],
    );
    final rig = await _pump(tester, source, canRequest: true, golden: true);
    rig.screen.currentState!.searchFor('avatar');
    await tester.pumpAndSettle();
    focusController!.focus(NgGlobalSearchKeys.tab(NgSearchKind.requestable));
    await tester.pumpAndSettle();
    await _press(tester, LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    await expectCanvas('sea-requestable-tab-1200');
  });
}
