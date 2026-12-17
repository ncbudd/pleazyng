import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/media_hub.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/ng/core/home/home_cache.dart';
import 'package:plezy/ng/core/home/home_extras.dart';
import 'package:plezy/ng/core/home/home_feed.dart';
import 'package:plezy/ng/core/home/home_row.dart';
import 'package:plezy/ng/tv/home/ng_home_actions.dart';
import 'package:plezy/ng/tv/home/ng_home_screen.dart';
import 'package:plezy/ng/tv/home/ng_spotlight.dart';
import 'package:plezy/ng/tv/theme/ng_tokens.dart';
import 'package:plezy/ng/tv/widgets/ng_surfaces.dart';

import '../../../test_helpers/media_items.dart';
import '../../harness/ng_tv_harness.dart';

/// R2 Home v2: the extra rows slot in between the base rows by order and load three at a time as focus goes down;
/// all rows are de-duplicated together (Keep watching exempt, one more appearance at most); the spotlight
/// rotates only while focus is in the rows and the remote is idle, and stops after two rounds.

const _titles = HomeRowTitles(
  keepWatching: 'Keep watching',
  justAddedMovies: 'Just added: movies',
  newEpisodes: 'New episodes of your shows',
  justAddedShows: 'Just added: TV',
);

const _summary = 'A long enough synopsis for the spotlight, well past the sixty characters it asks for.';

MediaItem _movie(String id, {int addedAt = 0}) => testMediaItem(
  id: id,
  kind: MediaKind.movie,
  title: 'Movie $id',
  year: 2020,
  serverId: 'tower',
  addedAt: addedAt,
  summary: _summary,
  artPath: '/art/$id',
);

MediaItem _episode(String id) => testMediaItem(
  id: id,
  kind: MediaKind.episode,
  title: 'Episode $id',
  grandparentId: 'show-$id',
  grandparentTitle: 'Show $id',
  parentIndex: 1,
  index: 2,
  serverId: 'tower',
  durationMs: 1000,
  viewOffsetMs: 300,
  summary: _summary,
  artPath: '/art/$id',
);

HomeRow _row(String id, HomeRowKind kind, List<MediaItem> items, {HomeCardShape shape = HomeCardShape.poster}) =>
    HomeRow(id: id, kind: kind, title: id, shape: shape, items: items);

class _Source extends ChangeNotifier implements HomeShelfSource {
  @override
  List<MediaItem> onDeck = const [];

  @override
  List<MediaHub> hubs = const [];

  @override
  bool isOnDeckLoading = true;

  @override
  bool areHubsLoading = true;

  @override
  Future<void> load() async {}

  void land(List<MediaItem> deck, List<MediaHub> value) {
    onDeck = deck;
    hubs = value;
    isOnDeckLoading = false;
    areHubsLoading = false;
    notifyListeners();
  }
}

class _Actions implements NgHomeActions {
  @override
  void open(BuildContext context, MediaItem item, {required bool keepWatching}) {}

  @override
  void play(BuildContext context, MediaItem item) {}

  @override
  void details(BuildContext context, MediaItem item) {}

  @override
  void showMenu(BuildContext focusContext) {}

  @override
  Widget decorate(
    BuildContext context,
    MediaItem item, {
    required bool keepWatching,
    required VoidCallback onRemovedFromKeepWatching,
    required Widget child,
  }) => child;

  @override
  Widget? artworkFor(MediaItem item) => const ColoredBox(color: Color(0xFF333333));
}

/// Extra rows on demand: [ensureLoaded] records how far Home asked and "loads" the rows of [available] up to it.
class _FakeExtras extends ChangeNotifier implements HomeExtras {
  _FakeExtras(this.available);

  final Map<HomeExtraKind, HomeRow> available;
  final List<int> asked = [];
  int _loaded = 0;

  @override
  List<HomeExtraKind> get plan => HomeExtraKind.values;

  @override
  List<HomeExtraRow> get rows => [
    for (final kind in plan.take(_loaded))
      if (available[kind] != null) HomeExtraRow(kind: kind, order: kind.order, row: available[kind]!),
  ];

  @override
  bool isLoading(HomeExtraKind kind) => false;

  @override
  bool get isAnyLoading => false;

  @override
  int get requestCount => asked.length;

  @override
  Future<void> ensureLoaded(int upTo) async {
    asked.add(upTo);
    _loaded = upTo;
    notifyListeners();
  }

  @override
  void reset() {
    _loaded = 0;
    notifyListeners();
  }
}

List<MediaHub> _hubs() => [
  MediaHub(
    id: 'recent',
    identifier: 'movie.recentlyadded',
    title: 'Recently Added Movies',
    type: 'movie',
    serverId: 'tower',
    items: [for (var i = 1; i <= 24; i++) _movie('new$i', addedAt: 1000 + i)],
  ),
  MediaHub(
    id: 'top',
    identifier: 'movie.topwatched',
    title: 'Top in Movies',
    type: 'movie',
    serverId: 'tower',
    items: [for (var i = 1; i <= 8; i++) _movie('top$i')],
  ),
];

List<MediaItem> _deck() => [_episode('kw1'), _episode('kw2'), _movie('kwm')];

void main() {
  group('compose', () {
    final kw = _row('kw', HomeRowKind.keepWatching, [
      _movie('kwm'),
      _episode('e1'),
      for (var i = 1; i <= 5; i++) _movie('k$i'),
    ]);
    final shortKw = _row('kw', HomeRowKind.keepWatching, [_movie('kwm'), _episode('e1')]);
    final justAdded = _row('movies', HomeRowKind.justAddedMovies, [for (var i = 1; i <= 8; i++) _movie('m$i')]);
    final hub = _row('hub', HomeRowKind.serverHub, [_movie('m1'), for (var i = 1; i <= 7; i++) _movie('h$i')]);

    test('extra rows go between the base rows by order; discovery last', () {
      final because = _row('because', HomeRowKind.becauseYouWatched, [for (var i = 1; i <= 8; i++) _movie('b$i')]);
      final discovery = _row('discovery', HomeRowKind.discovery, [for (var i = 1; i <= 8; i++) _movie('d$i')]);
      final rows = NgHomeScreen.compose(
        [kw, justAdded, hub],
        [
          HomeExtraRow(kind: HomeExtraKind.discovery, order: HomeExtraKind.discovery.order, row: discovery),
          HomeExtraRow(
            kind: HomeExtraKind.becauseYouWatched,
            order: HomeExtraKind.becauseYouWatched.order,
            row: because,
          ),
        ],
      );
      expect(rows.map((row) => row.id), ['kw', 'movies', 'because', 'hub', 'discovery']);
    });

    test('a title shows in Keep watching and one more row at most; short rows hide', () {
      final because = _row('because', HomeRowKind.becauseYouWatched, [
        _movie('kwm'), // In Keep watching: allowed once more.
        _movie('m2'), // Already in Just added: dropped.
        for (var i = 1; i <= 6; i++) _movie('b$i'),
      ]);
      final genre = _row('genre', HomeRowKind.genre, [
        _movie('kwm'), // Its one more appearance went to the row above.
        for (var i = 1; i <= 5; i++) _movie('b$i'), // All shown above: the row falls under six and hides.
        _movie('g1'),
      ]);
      final rows = NgHomeScreen.compose(
        [kw, justAdded, hub],
        [
          HomeExtraRow(kind: HomeExtraKind.becauseYouWatched, order: 30, row: because),
          HomeExtraRow(kind: HomeExtraKind.genreA, order: 50, row: genre),
        ],
      );
      final byId = {for (final row in rows) row.id: row};
      // kwm is in Keep watching: it never repeats below (R6 H1).
      expect(byId['because']!.items.map((item) => item.id), ['b1', 'b2', 'b3', 'b4', 'b5', 'b6']);
      expect(byId.containsKey('genre'), isFalse);
      expect(byId['hub']!.items.map((item) => item.id), isNot(contains('m1')), reason: 'm1 is in Just added');
    });

    test('a short Keep watching stays separate from the extra rows', () {
      final because = _row('because', HomeRowKind.becauseYouWatched, [for (var i = 1; i <= 8; i++) _movie('b$i')]);
      final rows = NgHomeScreen.compose(
        [shortKw],
        [HomeExtraRow(kind: HomeExtraKind.becauseYouWatched, order: 30, row: because)],
      );
      expect(rows.first.kind, HomeRowKind.keepWatching);
      expect(rows.first.items, hasLength(2));
      expect(rows.first.items.take(2).map((item) => item.id), ['kwm', 'e1']);
    });

    test('the spotlight titles are not repeated in the rows below it', () {
      final because = _row('because', HomeRowKind.becauseYouWatched, [for (var i = 1; i <= 8; i++) _movie('b$i')]);
      final rows = NgHomeScreen.compose(
        [kw, justAdded],
        [HomeExtraRow(kind: HomeExtraKind.becauseYouWatched, order: 30, row: because)],
        spotlight: [_movie('b1')],
      );
      expect(rows.firstWhere((row) => row.id == 'because').items.map((item) => item.id), isNot(contains('b1')));
    });
  });

  group('screen', () {
    late DateTime now;

    Future<(GlobalKey<NgHomeScreenState>, _Source, _FakeExtras, HomeFeed)> pump(
      WidgetTester tester,
      Map<HomeExtraKind, HomeRow> extraRows, {
      bool newProfile = false,
      bool besideRail = false,
    }) async {
      now = DateTime(2026, 12, 10, 20);
      final source = _Source();
      final feed = HomeFeed(
        source: source,
        cache: MemoryHomeCacheStore(),
        profileKey: 'v2',
        titles: _titles,
        clock: () => DateTime(2026, 12, 10, 20),
      );
      final extras = _FakeExtras(extraRows);
      final home = GlobalKey<NgHomeScreenState>();
      await pumpNgTv(
        tester,
        // besideRail: the page where the shell puts it, right of the resting rail, so rects are screen positions.
        Padding(
          padding: EdgeInsets.only(left: besideRail ? NgTokens.tv.railRestWidth : 0),
          child: NgHomeScreen(
            key: home,
            feed: feed,
            extras: extras,
            actions: _Actions(),
            showClock: false,
            clock: () => now,
          ),
        ),
      );
      source.land(newProfile ? const [] : _deck(), newProfile ? const [] : _hubs());
      await tester.pumpAndSettle();
      home.currentState!.focusActiveTabIfReady();
      await tester.pumpAndSettle();
      return (home, source, extras, feed);
    }

    Future<void> dispose(WidgetTester tester, HomeFeed feed) async {
      await tester.pumpWidget(const SizedBox());
      feed.dispose();
    }

    testWidgets('extra rows load three at a time as focus nears the end; collections use their tile', (tester) async {
      final rows = <HomeExtraKind, HomeRow>{
        HomeExtraKind.becauseYouWatched: _row('because', HomeRowKind.becauseYouWatched, [
          for (var i = 1; i <= 8; i++) _movie('b$i'),
        ]),
        HomeExtraKind.genreA: _row('genre', HomeRowKind.genre, [for (var i = 1; i <= 8; i++) _movie('g$i')]),
        HomeExtraKind.collections: _row('collections', HomeRowKind.collections, [
          for (var i = 1; i <= 6; i++)
            testMediaItem(id: 'c$i', kind: MediaKind.collection, title: 'Collection $i', serverId: 'tower'),
        ], shape: HomeCardShape.collection),
        HomeExtraKind.topRated: _row('top-rated', HomeRowKind.topRated, [for (var i = 1; i <= 8; i++) _movie('t$i')]),
      };
      final (home, _, extras, feed) = await pump(tester, rows);
      expect(extras.asked, [3], reason: 'the first three extra kinds start once Home has rows');
      final ids = home.currentState!.rows.map((row) => row.id).toList();
      expect(ids.indexOf('because'), greaterThan(ids.indexOf(home.currentState!.rows[1].id)));
      expect(ids.indexOf('because'), lessThan(ids.indexOf('genre')));
      expect(ids, isNot(contains('collections')), reason: 'the fourth extra kind waits for the next step');

      // Walk down the rows: near the end of what is loaded, the next three are asked for.
      while (extras.asked.length < 2) {
        final before = home.currentState!.rows.length;
        final focusedRow = home.currentState!.rows.indexWhere(
          (row) => focusedNgKey(tester)!.isWithin(NgHomeKeys.row(row)),
        );
        await pressKey(tester, LogicalKeyboardKey.arrowDown);
        if (extras.asked.length == 2) {
          expect(focusedRow + 1, greaterThanOrEqualTo(before - 3), reason: 'asked only near the end');
        }
      }
      expect(extras.asked, [3, 6]);
      final after = home.currentState!.rows.map((row) => row.id).toList();
      expect(after, containsAll(['collections', 'top-rated']));
      expect(after.indexOf('genre'), lessThan(after.indexOf('collections')));
      expect(home.currentState!.rows.firstWhere((row) => row.id == 'collections').shape, HomeCardShape.collection);

      await dispose(tester, feed);
    });

    testWidgets('a new profile (no history, no hubs) still gets library-wide rows, a spotlight and a full page', (
      tester,
    ) async {
      final rows = <HomeExtraKind, HomeRow>{
        HomeExtraKind.genreA: _row('genre', HomeRowKind.genre, [for (var i = 1; i <= 8; i++) _movie('g$i')]),
        HomeExtraKind.topRated: _row('top-rated', HomeRowKind.topRated, [for (var i = 1; i <= 8; i++) _movie('t$i')]),
        HomeExtraKind.discovery: _row('discovery', HomeRowKind.discovery, [for (var i = 1; i <= 8; i++) _movie('d$i')]),
      };
      final (home, _, extras, feed) = await pump(tester, rows, newProfile: true);
      expect(extras.asked, isNotEmpty, reason: 'extra rows start even though the base rows came back empty');
      while (extras.asked.length < 3 && home.currentState!.rows.length < 3) {
        await extras.ensureLoaded(extras.asked.last + 3);
        await tester.pumpAndSettle();
      }
      expect(home.currentState!.rows, isNotEmpty);
      final spotlight = tester.widget<NgSpotlight>(find.byType(NgSpotlight));
      expect(spotlight.picks, isNotEmpty, reason: 'picks come from the library-wide rows');
      expect(find.text('Add some media to your libraries'), findsNothing);
      final screen = tester.view.physicalSize / tester.view.devicePixelRatio;
      expect(tester.getSize(find.byType(NgHomeScreen)), screen, reason: 'Home always fills the page');
      await dispose(tester, feed);
    });

    testWidgets('an empty Home still fills the whole page', (tester) async {
      final (_, _, _, feed) = await pump(tester, const {}, newProfile: true);
      final screen = tester.view.physicalSize / tester.view.devicePixelRatio;
      expect(tester.getSize(find.byType(NgHomeScreen)), screen);
      await dispose(tester, feed);
    });

    testWidgets('spotlight arrows cycle through recommendations in both directions', (tester) async {
      final (_, _, _, feed) = await pump(tester, const {});
      NgSpotlight spotlight() => tester.widget<NgSpotlight>(find.byType(NgSpotlight));
      final labels = MaterialLocalizations.of(tester.element(find.byType(NgSpotlight)));
      final initial = spotlight().index;
      final count = spotlight().picks.length;
      expect(count, greaterThan(1));

      await tester.tap(find.bySemanticsLabel(labels.previousPageTooltip));
      await tester.pumpAndSettle();
      expect(spotlight().index, (initial - 1) % count);

      await tester.tap(find.bySemanticsLabel(labels.nextPageTooltip));
      await tester.pumpAndSettle();
      expect(spotlight().index, initial);

      await dispose(tester, feed);
    });

    testWidgets('the spotlight rotates while idle in the rows but holds still while Play or Details has focus', (
      tester,
    ) async {
      final (home, _, _, feed) = await pump(tester, const {});
      expect(home.currentState!.autoSteps, 0);
      now = now.add(const Duration(minutes: 5));
      await tester.pump(const Duration(seconds: 9));
      expect(home.currentState!.autoSteps, 1, reason: 'idle in the rows: the picks rotate');

      await pressKey(tester, LogicalKeyboardKey.arrowUp);
      await tester.pump(const Duration(milliseconds: 400));
      expect(focusedNgKey(tester), anyOf(NgSpotlightKeys.play, NgSpotlightKeys.details));
      final steps = home.currentState!.autoSteps;
      now = now.add(const Duration(minutes: 5));
      await tester.pump(const Duration(seconds: 9));
      now = now.add(const Duration(minutes: 5));
      await tester.pump(const Duration(seconds: 9));
      expect(home.currentState!.autoSteps, steps, reason: 'Play has focus: the hero does not change under the button');

      await dispose(tester, feed);
    });

    testWidgets('spotlight: follows the focused card in the rows', (tester) async {
      final (home, _, _, feed) = await pump(tester, const {});
      List<MediaItem> picks() => (tester.widget(find.byType(NgSpotlight)) as NgSpotlight).picks;
      expect(focusedNgKey(tester)!.isWithin(NgHomeKeys.root), isTrue, reason: 'Home opens on the first row (12-11)');
      expect(focusedNgKey(tester), isNot(NgSpotlightKeys.play));

      // At rest the hero keeps the page's own pick (and its Tonight's pick kicker); once the viewer moves, after the
      // pause it shows exactly the focused card's item, without pills' kicker.
      await tester.pump(const Duration(milliseconds: 400));
      expect(picks().length, greaterThan(1), reason: 'at rest: the pick list, not a followed card');
      await pressKey(tester, LogicalKeyboardKey.arrowRight);
      await tester.pump(const Duration(milliseconds: 400));
      expect(picks(), hasLength(1));
      expect(picks().single.id, home.currentState!.rows.first.items[1].id);
      expect(home.currentState!.autoSteps, 0, reason: 'no rotation while the hero follows focus');

      await dispose(tester, feed);
    });

    // S4 (the owner's Obsidian restyle) replaces Nick 12-11's "row-mates not dimmed": every unfocused card now rests at
    // 86% brightness so the single focused card commands the eye, and the glow under it is the art's accent.
    testWidgets("unfocused cards rest at 82% brightness (S4); the focused card carries the accent underglow", (
      tester,
    ) async {
      final (_, _, _, feed) = await pump(tester, const {}, besideRail: true);
      final frames = tester.widgetList<NgCardFrame>(find.byType(NgCardFrame)).toList();
      expect(frames[0].focused, isTrue, reason: 'Home opens on the first Keep watching card');
      expect(NgTokens.tv.focus.restBrightness, 0.84, reason: 'cards recede at rest (S4)');
      expect(NgTokens.tv.focus.cardGlowFor(const Color(0xFF3366CC)), isNotEmpty);
      await dispose(tester, feed);
    });

    testWidgets('home geometry holds on the 1200 x 675 canvas (S2 order, 420 x 120 logo box; within 2 dp)', (
      tester,
    ) async {
      final (_, _, _, feed) = await pump(tester, const {}, besideRail: true);
      Rect screen(Finder finder) => tester.getRect(finder);
      void near(double actual, double spec, String what) =>
          expect((actual - spec).abs() <= 2, isTrue, reason: '$what: $actual, expected $spec');

      // Content from x 104, pills 18 apart, y 240 to 276; meta y 158; synopsis y 182, 460 wide, two lines.
      final pills = find.byType(NgPillButton);
      final play = screen(pills.first);
      near(play.left, 104, 'Play left');
      near(screen(pills.at(1)).left - play.right, 9, 'pill gap');
      near(play.top, 214, 'pills top');
      near(play.bottom, 248, 'pills bottom');
      near(screen(find.textContaining('A long enough', findRichText: true).first).top, 166, 'synopsis top');
      expect(
        screen(find.textContaining('A long enough', findRichText: true).first).width <= 462,
        isTrue,
        reason: 'synopsis at most 460 wide',
      );
      near(
        screen(find.descendant(of: find.byType(NgSpotlight), matching: find.textContaining('2020')).first).top,
        144,
        'meta top',
      );
      expect(screen(find.byType(NgSpotlight)).top, 0);
      // The kicker sits 6 above the title block, whose bottom is the logo box's bottom (y 150).
      final kicker = find.descendant(
        of: find.byType(NgSpotlight),
        matching: find.textContaining(RegExp('pick|added', caseSensitive: false)),
      );
      expect(screen(kicker.first).bottom < 134, isTrue, reason: 'the kicker above the logo box');
      // The art full-bleed across the top (S2 home.png): the whole canvas width, the rail included, 300 tall.
      final art = screen(find.byType(NgSpotlightBackdrop));
      near(art.left, 0, 'art left');
      near(art.right, 1200, 'art right (the canvas edge)');
      near(art.top, 0, 'art top');
      near(art.bottom, NgSpotlightBackdrop.boxHeight, 'art bottom (it bleeds behind the first row, Nick 12-11)');

      // Keep watching: title y 300; cards 176 x 99 at y 341 (title gap 15, so the focus ring clears the title by 10+), pitch 188, from x 104.
      // S4 round 2: 8 dp more air above row 1 (the coordinator's +10 px at 1920).
      near(screen(find.text('Keep watching')).top, 270, 'Keep watching title');
      final frames = tester.widgetList<NgCardFrame>(find.byType(NgCardFrame)).toList();
      final kwFrames = find.byType(NgCardFrame);
      final first = screen(kwFrames.at(0));
      final second = screen(kwFrames.at(1));
      // The focused row's first card sits one lead inset right of the title (clear of the rail divider); other rows rest on it.
      near(first.left, 104 + 14, 'first card left');
      near(screen(find.text('Keep watching')).left, 104, 'row title left');
      near(first.top, 311, 'cards top');
      near(first.width, 176, 'card width');
      near(first.height, 99, 'card height');
      near(second.left - first.left, 188, 'card pitch');
      expect(frames.length, greaterThan(3));

      // Row 2 (R6 row pitch: caption band reserved, 20 clear): title y 520 (the landscape caption slot holds two title lines, 12-11); posters 100 x 150 at y 561.
      near(screen(find.text('Just added: movies')).top, 490, 'row 2 title');
      final posterIndex = frames.indexWhere((frame) => frame.size == NgTokens.tv.posterSize);
      final poster = screen(kwFrames.at(posterIndex));
      near(poster.top, 531, 'posters top');
      near(poster.width, 100, 'poster width');
      near(poster.height, 150, 'poster height');
      near(poster.left, 104, 'posters left');
      await dispose(tester, feed);
    });
  });
}
