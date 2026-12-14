import 'package:plezy/services/settings_service.dart';
import 'package:plezy/ng/core/home/home_engine.dart';
import '../../../test_helpers/prefs.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/media_hub.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/ng/core/home/home_cache.dart';
import 'package:plezy/ng/core/home/home_feed.dart';
import 'package:plezy/ng/core/home/home_row.dart';
import 'package:plezy/ng/tv/home/ng_home_actions.dart';
import 'package:plezy/ng/tv/home/ng_home_screen.dart';
import 'package:plezy/ng/tv/home/ng_spotlight.dart';

import '../../../test_helpers/media_items.dart';
import '../../harness/ng_tv_harness.dart';

/// R1.1: Home never sits on one row. Shelves render as they land; a shelf that hangs (the 12-10 Shield case: one
/// Plex server timing out while the profile binder re-fetched mid-load) is asked for once more, and Home goes on
/// without it. The spotlight falls back to Keep watching until the hub rows arrive.

const _titles = HomeRowTitles(
  keepWatching: 'Keep watching',
  justAddedMovies: 'Just added: movies',
  newEpisodes: 'New episodes of your shows',
  justAddedShows: 'Just added: TV',
);

const _summary = 'A long enough synopsis for the spotlight, well past the sixty characters it asks for.';

/// Discover as the shell sees it: both shelves start loading; [load] is counted and may answer through [onLoad].
class _ScriptedSource extends ChangeNotifier implements HomeShelfSource {
  @override
  List<MediaItem> onDeck = const [];

  @override
  List<MediaHub> hubs = const [];

  @override
  bool isOnDeckLoading = true;

  @override
  bool areHubsLoading = true;

  int loads = 0;
  void Function()? onLoad;

  @override
  Future<void> load() async {
    loads++;
    onLoad?.call();
  }

  void landOnDeck(List<MediaItem> items) {
    onDeck = items;
    isOnDeckLoading = false;
    notifyListeners();
  }

  void landHubs(List<MediaHub> value) {
    hubs = value;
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

/// A started episode with art and a synopsis, so it can stand in as a spotlight pick.
MediaItem _episode(String id, String show) => testMediaItem(
  id: id,
  kind: MediaKind.episode,
  title: 'Episode $id',
  grandparentId: show,
  grandparentTitle: 'Show $show',
  parentIndex: 1,
  index: 2,
  serverId: 'tower',
  durationMs: 1000,
  viewOffsetMs: 300,
  summary: _summary,
  artPath: '/art/$id',
);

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

/// The healthy server's hubs. The other server (the one that timed out) contributes nothing.
List<MediaHub> _towerHubs() => [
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

List<MediaItem> _keepWatching() => [_episode('kw1', 'a'), _episode('kw2', 'b'), _episode('kw3', 'c')];

class _Rig {
  _Rig(this.source, this.binding, this.feed, this.home);

  final _ScriptedSource source;
  final ValueNotifier<bool> binding;
  final HomeFeed feed;
  final GlobalKey<NgHomeScreenState> home;

  List<MediaItem> get picks {
    final spotlight = find.byType(NgSpotlight);
    return spotlight.evaluate().isEmpty ? const [] : (spotlight.evaluate().single.widget as NgSpotlight).picks;
  }

  Future<void> dispose(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    feed.dispose();
    binding.dispose();
  }
}

Future<_Rig> _pump(WidgetTester tester) async {
  final source = _ScriptedSource();
  final binding = ValueNotifier(false);
  final feed = HomeFeed(
    source: source,
    cache: MemoryHomeCacheStore(),
    profileKey: 'progressive',
    titles: _titles,
    clock: () => DateTime(2026, 12, 10, 20),
    binding: binding,
  );
  final home = GlobalKey<NgHomeScreenState>();
  await pumpNgTv(tester, NgHomeScreen(key: home, feed: feed, actions: _Actions(), showClock: false));
  home.currentState!.focusActiveTabIfReady();
  await tester.pump();
  return _Rig(source, binding, feed, home);
}

/// The shell's side of playback: Home is hidden (the player route pushes), the card loses focus, and on the way back
/// Home is shown and refreshed before Flutter hands focus back to the same card node.
Future<void> _playerOverHome(WidgetTester tester, _Rig rig) async {
  final home = rig.home.currentState!;
  final card = FocusManager.instance.primaryFocus!;
  home.onTabHidden();
  card.unfocus();
  await tester.pump();
  home.onTabShown();
  home.refresh();
  card.requestFocus();
  await tester.pump();
}

void main() {
  test('all twelve configured shelves keep their order including music and photos', () {
    final hubs = [
      for (int j = 0; j < 10; j++)
        MediaHub(
          id: 'custom$j',
          identifier: 'custom$j',
          title: 'Row $j',
          type: 'movie',
          serverId: 'tower',
          items: [for (int i = 0; i < 10; i++) _movie('hub$j-v$i')],
        ),
      for (final k in [MediaKind.album, MediaKind.photo])
        MediaHub(
          id: k.name,
          identifier: 'custom-${k.name}',
          title: k.name,
          type: k.name,
          serverId: 'tower',
          items: [
            for (int i = 0; i < 10; i++)
              testMediaItem(id: '${k.name}$i', serverId: 'tower', kind: k, title: '${k.name} $i'),
          ],
        ),
    ];
    final ctx = HomeContext(
      HomeInputs(onDeck: [], hubs: hubs.reversed.toList(), titles: _titles, day: DateTime(2026, 12, 14), seed: 'one'),
    );
    final rows = const ServerHubsSource().build(ctx);
    expect(rows.length, 12);
    expect(rows.any((r) => r.title == 'photo' || r.title == 'album'), true);
    expect(configuredHomeRows(hubs).map((r) => r.title), hubs.map((h) => h.title));
  });

  testWidgets('Home hides spoilers independently of the backdrop and viewing rows', (tester) async {
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    addTearDown(SettingsService.resetForTesting);
    final settings = await SettingsService.getInstance();
    await settings.write(SettingsService.hideSpoilers, true);
    await settings.write(SettingsService.showHomeBackdrop, false);
    final rig = await _pump(tester);
    rig.source.landOnDeck(_keepWatching());
    rig.source.landHubs([]);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 950));
    await tester.pump(const Duration(milliseconds: 450));
    expect(find.text('Keep watching'), findsOneWidget);
    expect(find.byType(NgSpotlight), findsOneWidget);
    expect(find.textContaining('long enough synopsis', findRichText: true), findsNothing);
    expect(find.byType(NgSpotlightBackdrop), findsNothing);
    await settings.write(SettingsService.hideSpoilers, false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.textContaining('long enough synopsis', findRichText: true), findsWidgets);
    await settings.write(SettingsService.continueWatchingOnHome, false);
    await settings.write(SettingsService.nextUpOnHome, false);
    await tester.pump();
    expect(find.byKey(const ValueKey('ng-home-layout')), findsOneWidget);
    expect(find.byKey(const ValueKey('ng-home-refresh')), findsOneWidget);
    ngTvController.focus(NgHomeKeys.state(0));
    await tester.pump();
    await pressKey(tester, LogicalKeyboardKey.arrowRight);
    expect(focusedNgKey(tester), NgHomeKeys.state(1));
    await pressKey(tester, LogicalKeyboardKey.arrowLeft);
    expect(focusedNgKey(tester), NgHomeKeys.state(0));
    expect(find.text('Keep watching'), findsNothing);
    await rig.dispose(tester);
  });
  testWidgets('one shelf hanging, a binder refresh mid-load: Keep watching renders, the retry brings the other rows', (
    tester,
  ) async {
    final rig = await _pump(tester);

    // Keep watching lands; the hub pass hangs (one server not answering, the binder about to re-fetch).
    rig.source.landOnDeck(_keepWatching());
    await tester.pump();
    expect(find.text('Keep watching'), findsOneWidget, reason: 'Keep watching does not wait for the hubs');
    final kwRow = rig.feed.model.rows.single;
    expect(kwRow.kind, HomeRowKind.keepWatching);
    expect(focusedNgKey(tester), NgHomeKeys.item(kwRow, kwRow.items.first));
    expect(rig.picks, isEmpty, reason: 'no fallback before the hubs have had a few seconds');

    // The profile binder re-fetches mid-load and settles; the feed asks once more and the healthy server answers.
    rig.source.onLoad = () => rig.source.landHubs(_towerHubs());
    rig.binding.value = true;
    await tester.pump(const Duration(milliseconds: 500));
    expect(rig.source.loads, 0);
    rig.binding.value = false;
    await tester.pump();
    expect(rig.source.loads, 1, reason: 'a settled re-bind retries the shelf still out, once');

    await tester.pump();
    expect(find.text('Just added: movies'), findsOneWidget);
    expect(find.text('Top in Movies'), findsOneWidget);
    expect(rig.feed.model.spotlight, isNotEmpty, reason: 'the spotlight now comes from the hub rows');
    expect(rig.feed.model.spotlight.every((item) => item.kind == MediaKind.movie), isTrue);
    expect(
      focusedNgKey(tester)!.isWithin(NgHomeKeys.root) && focusedNgKey(tester) != NgSpotlightKeys.play,
      isTrue,
      reason: 'the picks arriving leave the ring on the first row card (Home starts on Keep watching)',
    );

    // A second re-bind does not retry again.
    rig.binding.value = true;
    await tester.pump();
    rig.binding.value = false;
    await tester.pump();
    expect(rig.source.loads, 1);

    await rig.dispose(tester);
  });

  testWidgets('hubs that never arrive: fallback spotlight after a few seconds, one retry at 8 s, then Home goes on', (
    tester,
  ) async {
    final rig = await _pump(tester);
    rig.source.landOnDeck(_keepWatching());
    await tester.pump();

    await tester.pump(const Duration(seconds: 3));
    expect(rig.feed.model.spotlight, isNotEmpty, reason: 'picks come from Keep watching while the hub rows are out');
    expect(rig.feed.model.spotlight.map((item) => item.id), everyElement(isIn(['kw1', 'kw2', 'kw3'])));
    expect(
      focusedNgKey(tester)!.isWithin(NgHomeKeys.root),
      isTrue,
      reason: 'the spotlight arriving keeps focus on the row',
    );

    await tester.pump(const Duration(seconds: 5));
    expect(rig.source.loads, 1, reason: 'the shelf still out at 8 s is asked for once more');
    expect(rig.feed.hubsState, HomePartState.waiting);

    await tester.pump(const Duration(seconds: 8));
    expect(rig.feed.hubsState, HomePartState.timedOut);
    expect(rig.source.loads, 1, reason: 'no second retry');
    expect(find.text('Keep watching'), findsOneWidget);
    expect(rig.feed.isWaiting, isFalse, reason: 'no placeholder rows once the hubs have timed out');

    // The hubs turn up late after all: they are taken, and the picks switch without moving focus.
    rig.source.landHubs(_towerHubs());
    await tester.pump();
    expect(rig.feed.hubsState, HomePartState.loaded);
    expect(find.text('Just added: movies'), findsOneWidget);
    expect(rig.feed.model.spotlight.every((item) => item.kind == MediaKind.movie), isTrue);
    expect(focusedNgKey(tester), isNot(NgSpotlightKeys.play));
    expect(focusedNgKey(tester)!.isWithin(NgHomeKeys.root), isTrue);

    await rig.dispose(tester);
  });

  testWidgets('the hub rows land first: they render while Keep watching is still out', (tester) async {
    final rig = await _pump(tester);
    rig.source.landHubs(_towerHubs());
    await tester.pump();
    expect(find.text('Just added: movies'), findsOneWidget);
    expect(find.text('Keep watching'), findsNothing);
    expect(rig.picks, isNotEmpty);

    rig.source.landOnDeck(_keepWatching());
    await tester.pump();
    await tester.pump();
    expect(find.text('Keep watching'), findsOneWidget);
    final kwRow = rig.feed.model.rows.first;
    expect(kwRow.kind, HomeRowKind.keepWatching);
    expect(
      focusedNgKey(tester)!.isWithin(NgHomeKeys.row(kwRow)),
      isTrue,
      reason: 'the ring moves to Keep watching when it lands (Home was asked before it did)',
    );

    await rig.dispose(tester);
  });

  testWidgets('back from playback the Keep watching order changes: the ring stays on the title that was played', (
    tester,
  ) async {
    final rig = await _pump(tester);
    rig.source.landHubs(_towerHubs());
    rig.source.landOnDeck(_keepWatching());
    await tester.pump();
    await tester.pump();
    final kwRow = rig.feed.model.rows.first;
    expect(focusedNgKey(tester), NgHomeKeys.item(kwRow, kwRow.items.first), reason: 'starts on slot 1');
    // Playback of kw1 returns; another title (kw3) is now listed first and kw1 moves to slot 2.
    rig.home.currentState!.refresh();
    rig.source.landOnDeck([_episode('kw3', 'c'), _episode('kw1', 'a'), _episode('kw2', 'b')]);
    await tester.pump();
    await tester.pump();
    await tester.pump();
    final after = rig.feed.model.rows.first;
    expect(after.items.first.id, 'kw3');
    expect(
      focusedNgKey(tester),
      NgHomeKeys.item(after, after.items[1]),
      reason: 'the ring follows kw1, the title played',
    );
    expect(after.items[1].id, 'kw1');
    await rig.dispose(tester);
  });

  List<MediaItem> five() => [for (var i = 1; i <= 5; i++) _episode('kw$i', 'show$i')];

  /// The 12-12 device failure: the viewer is on the 4th card, plays it, comes back (the player over Home), and the
  /// on-deck answer has the title first. The ring stayed on the 4th slot (another title) and the played one was
  /// off to the left of the row, so it looked dropped.
  testWidgets(
    'back from playing the 4th Keep watching card: the ring follows the title to slot 1 and the hero with it',
    (tester) async {
      final rig = await _pump(tester);
      rig.source.landHubs(_towerHubs());
      rig.source.landOnDeck(five());
      await tester.pump();
      await tester.pump();
      final kwRow = rig.feed.model.rows.first;
      for (var i = 0; i < 3; i++) {
        await pressKey(tester, LogicalKeyboardKey.arrowRight);
      }
      expect(focusedNgKey(tester), NgHomeKeys.item(kwRow, kwRow.items[3]), reason: 'on the 4th card (kw4)');
      expect(kwRow.items[3].id, 'kw4');

      await _playerOverHome(tester, rig);
      // Playback saved progress: kw4 is the most recent, so the server lists it first.
      rig.source.landOnDeck([five()[3], five()[0], five()[1], five()[2], five()[4]]);
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));

      final after = rig.feed.model.rows.first;
      expect(after.items.map((i) => i.id).take(5), ['kw4', 'kw1', 'kw2', 'kw3', 'kw5']);
      expect(
        focusedNgKey(tester),
        NgHomeKeys.item(after, after.items.first),
        reason: 'the ring is on the title just played',
      );
      expect(
        FocusManager.instance.primaryFocus!.rect.left,
        lessThan(60),
        reason: 'and that card sits at the row start',
      );
      await tester.pump(const Duration(milliseconds: 500));
      expect(rig.picks.map((i) => i.id), ['kw4'], reason: 'the hero names the title the ring is on');
      await rig.dispose(tester);
    },
  );

  testWidgets('back from playing a title the server no longer lists: the ring goes to slot 1 of the new row', (
    tester,
  ) async {
    final rig = await _pump(tester);
    rig.source.landHubs(_towerHubs());
    rig.source.landOnDeck(five());
    await tester.pump();
    await tester.pump();
    for (var i = 0; i < 3; i++) {
      await pressKey(tester, LogicalKeyboardKey.arrowRight);
    }
    await _playerOverHome(tester, rig);
    // kw4 finished (watched): it is gone from the answer.
    rig.source.landOnDeck([five()[0], five()[1], five()[2], five()[4]]);
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    final after = rig.feed.model.rows.first;
    expect(after.items.any((i) => i.id == 'kw4'), isFalse);
    expect(focusedNgKey(tester), NgHomeKeys.item(after, after.items.first));
    await tester.pump(const Duration(milliseconds: 500));
    expect(rig.picks.map((i) => i.id), [after.items.first.id], reason: 'and the hero names that title');
    await rig.dispose(tester);
  });
}
