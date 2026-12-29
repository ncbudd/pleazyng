import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';
import 'package:plezy/providers/watch_state_store.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/utils/watch_state_notifier.dart';
import 'package:plezy/widgets/unwatched_count_badge.dart';
import 'package:plezy/ng/tv/home/ng_home_cards.dart';
import '../../test_helpers/prefs.dart';
import 'package:plezy/navigation/ui_hooks.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/ng/core/detail/ng_person_controller.dart';
import 'package:plezy/ng/core/library/ng_copy_watch_sync.dart';
import 'package:plezy/ng/tv/detail/ng_person_page.dart';
import 'package:plezy/ng/tv/onboarding/ng_onb_page.dart';

import '../../test_helpers/media_items.dart';
import '../kit/kit_board.dart' show loadNgFonts;
import 'detail_fixtures.dart';
import 's3c_board.dart';

class _Source implements NgPersonSource {
  _Source(this.items, [this.bio]);

  final String? bio;

  final List<MediaItem> items;

  @override
  Future<NgPersonDetailsView?> details() async => (
    biography:
        bio ??
        'Known for science fiction and for playing strong, exacting characters across five decades of film, '
            'from deep-space horror to nature documentaries and comedy.Her work spans stage and screen.',
    facts: 'Born 1949, New York',
  );

  @override
  Future<List<MediaItem>> titles() async => items;
}

List<MediaItem> _titles() {
  MediaItem movie(String id, String title, int year, String poster, {int height = 1080}) => testMediaItem(
    id: id,
    kind: MediaKind.movie,
    title: title,
    year: year,
    thumbPath: 'art:kit-$poster-poster.jpg',
    mediaVersions: [boardVersion(id: '$id-v', height: height, videoCodec: 'hevc', audioCodec: 'eac3', channels: 6)],
    serverId: 's1',
  );
  return [
    movie('arrival', 'Arrival', 2016, 'arrival-2016', height: 2160),
    movie('dune', 'Dune', 2021, 'dune-2021'),
    movie('nemo', 'Finding Nemo', 2003, 'finding-nemo-2003', height: 2160),
    movie('gravity', 'Gravity', 2013, 'gravity-2013'),
    movie('bttf', 'Back to the Future', 1985, 'back-to-the-future-1985'),
    movie('coco', 'Coco', 2017, 'coco-2017'),
    movie('elf', 'Elf', 2003, 'elf-2003'),
    movie('coraline', 'Coraline', 2009, 'coraline-2009'),
    movie('godzilla', 'Godzilla Minus One', 2023, 'godzilla-minus-one-2023'),
  ];
}

Future<NgPersonController> _pumpPerson(
  WidgetTester tester, {
  Size canvas = boardCanvas,
  bool golden = false,
  List<MediaItem>? titles,
  String? bio,
}) async {
  final items = titles ?? _titles();
  NgClock.debugNow = () => DateTime(2026, 12, 10, 20, 58);
  addTearDown(() => NgClock.debugNow = null);
  await BoardArt.prepare(tester, ['art:person-sigourney-weaver.jpg', for (final i in items) i.thumbPath]);
  final controller = NgPersonController(
    name: 'Sigourney Weaver',
    thumbPath: 'art:person-sigourney-weaver.jpg',
    role: 'Dr. Grace Augustine',
    thumbServerId: 's1',
    serverName: 'Tower',
    source: _Source(items, bio),
  );
  addTearDown(controller.dispose);
  await tester.runAsync(controller.load);
  await pumpCanvas(
    tester,
    NgPersonPage(controller: controller, actions: FakeDetailActions()),
    canvas: canvas,
    golden: golden,
  );
  await tester.pump();
  await settleArt(tester);
  return controller;
}

void main() {
  test('filmography groups identified copies and keeps remakes, exclusions and opt-out', () async {
    final items = [
      for (final id in ['one', 'two', 'remake'])
        testMediaItem(
          id: id,
          title: 'Same name',
          kind: MediaKind.movie,
          serverId: 's1',
          libraryId: id,
          guid: id == 'remake' ? 'plex://movie/b' : 'plex://movie/a',
        ),
    ];
    final registry = NgCopyRegistry.instance;
    addTearDown(registry.clear);
    Future<int> count({bool merge = true, Set<String> excluded = const {}}) async {
      final c = NgPersonController(
        name: 'Actor',
        source: _Source(items),
        mergeCopies: merge,
        excludedLibraries: excluded,
      );
      addTearDown(c.dispose);
      await c.load();
      return c.count(NgPersonFilter.movies);
    }

    expect(await count(merge: false), 3);
    expect(await count(excluded: {items[1].libraryGlobalKey!}), 3);
    expect(await count(), 2);
    expect(registry.siblingsOf(items.first.globalKey).single.globalKey, items[1].globalKey);
  });

  test('a kind with no titles gets no chip', () async {
    final c = NgPersonController(
      name: 'Actor',
      source: _Source([testMediaItem(id: 'one', title: 'A film', kind: MediaKind.movie, serverId: 's1')]),
    );
    addTearDown(c.dispose);
    await c.load();
    expect(c.filters, [NgPersonFilter.all, NgPersonFilter.movies]);
  });

  setUpAll(() async {
    LocaleSettings.setLocaleSync(AppLocale.en);
    await loadNgFonts();
  });

  setUp(() => UiHooks.tvScreens = null);
  tearDown(() => UiHooks.tvScreens = null);

  group('person page goldens (S3 det-03)', () {
    testWidgets('person', (tester) async {
      await _pumpPerson(tester, golden: true);
      await expectCanvas('s3c-person');
    });

    testWidgets('person-1200', (tester) async {
      await _pumpPerson(tester, canvas: tvCanvas, golden: true);
      await expectCanvas('s3c-person-1200');
    });
  });

  group('person page behaviour', () {
    testWidgets('movie and show badges follow playback, filters and appearance preferences', (tester) async {
      resetSharedPreferencesForTest();
      await SettingsService.getInstance();
      final settings = SettingsService.instance;
      await settings.write(SettingsService.showWatchedIndicators, true);
      await settings.write(SettingsService.showUnwatchedCount, true);
      final movie = _titles().first.withWatchedFlag(true);
      final show = testMediaItem(id: 'tv', serverId: 's1', kind: MediaKind.show, leafCount: 8, viewedLeafCount: 8);
      final partial = testMediaItem(id: 'some', serverId: 's1', kind: MediaKind.show, leafCount: 8, viewedLeafCount: 4);
      final rewatch = testMediaItem(
        id: 'again',
        serverId: 's1',
        kind: MediaKind.movie,
        viewCount: 1,
        viewOffsetMs: 10,
        durationMs: 100,
      );
      final controller = NgPersonController(name: 'Actor', source: _Source([movie, show, partial, rewatch]));
      final store = WatchStateStore();
      addTearDown(store.dispose);
      addTearDown(controller.dispose);
      addTearDown(NgCopyRegistry.instance.clear);
      await BoardArt.prepare(tester, [movie.thumbPath]);
      await controller.load();
      await pumpCanvas(
        tester,
        ChangeNotifierProvider.value(
          value: store,
          child: NgPersonPage(controller: controller, actions: FakeDetailActions()),
        ),
      );
      await tester.pump();
      Finder on(MediaItem item, Finder badge) =>
          find.descendant(of: find.byKey(ValueKey('ng-person-title-${item.globalKey}')), matching: badge);
      final check = find.byIcon(Symbols.check_rounded);
      expect(on(movie, check), findsOneWidget);
      expect(on(show, check), findsOneWidget);
      expect(on(rewatch, check), findsNothing);
      expect(on(partial, find.byType(UnwatchedCountBadge)), findsOneWidget);
      expect(
        tester.getRect(on(movie, check)).overlaps(tester.getRect(on(movie, find.byType(NgQualityBadges)))),
        isFalse,
      );
      await settings.write(SettingsService.showWatchedIndicators, false);
      await tester.pump();
      expect(on(movie, check), findsNothing);
      expect(on(partial, find.byType(UnwatchedCountBadge)), findsOneWidget);
      await settings.write(SettingsService.showWatchedIndicators, true);
      WatchStateNotifier().notifyWatched(item: movie, isNowWatched: false);
      await tester.pump();
      await tester.pump();
      expect(on(movie, check), findsNothing);
      expect(on(show, check), findsOneWidget);
      controller.select(controller.filters.indexOf(NgPersonFilter.shows));
      await tester.pump();
      expect(on(show, check), findsOneWidget);
      WatchStateNotifier().notifyWatched(item: partial);
      await tester.pump();
      await tester.pump();
      expect(on(partial, check), findsOneWidget);
      expect(on(partial, find.byType(UnwatchedCountBadge)), findsNothing);
    });

    testWidgets('filmography honors sharing without moving the check to unrelated titles', (tester) async {
      final movies = [
        for (final id in ['one', 'two'])
          testMediaItem(
            id: id,
            kind: MediaKind.movie,
            title: 'Movie',
            libraryId: id,
            serverId: 's1',
            guid: 'plex://movie/group',
            viewCount: id == 'two' ? 1 : 0,
          ),
      ];
      addTearDown(NgCopyRegistry.instance.clear);
      for (final shared in [true, false]) {
        final controller = NgPersonController(name: 'Actor', source: _Source(movies), shareWatched: shared);
        addTearDown(controller.dispose);
        await controller.load();
        expect(controller.shown, hasLength(1));
        final display = controller.shown.single.item;
        expect(display.id, 'one');
        await pumpCanvas(tester, NgPersonPage(controller: controller, actions: FakeDetailActions()));
        await tester.pump();
        expect(
          find.descendant(
            of: find.byKey(ValueKey('ng-person-title-${display.globalKey}')),
            matching: find.byIcon(Symbols.check_rounded),
          ),
          shared ? findsOneWidget : findsNothing,
        );
      }
    });

    testWidgets('shows the name, the filter chips with counts and the titles; the bio spacing is tidied', (
      tester,
    ) async {
      final c = await _pumpPerson(tester);
      expect(find.text('Sigourney Weaver'), findsWidgets);
      expect(c.count(NgPersonFilter.all), 9);
      expect(find.textContaining('comedy. Her work'), findsOneWidget);
      expect(find.textContaining('1080p'), findsNothing);
    });

    testWidgets('the name keeps a clear gap from the portrait', (tester) async {
      await _pumpPerson(tester);
      final portrait = tester.getRect(find.byKey(const ValueKey('portrait')));
      final name = tester.getRect(find.byKey(const ValueKey('name')));
      // The page is drawn at 2x on the board canvas: 20 dp of clear room is 40 px.
      expect(name.left - portrait.right, greaterThanOrEqualTo(40));
    });

    testWidgets('the posters line up with the filter chips above them', (tester) async {
      final c = await _pumpPerson(tester);
      final first = c.shown.first.item.globalKey;
      final poster = tester.getRect(find.byKey(ValueKey('ng-person-title-$first')));
      final chips = tester.getRect(find.byKey(const ValueKey('chips')));
      // 6 dp in, so the grown card's ring lands on the line (the page is drawn at 2x).
      expect(poster.left - chips.left, closeTo(12, 2));
    });

    List<MediaItem> credits(int count) {
      final originals = _titles();
      return [
        for (var i = 0; i < count; i++)
          originals[i % originals.length].copyWith(id: 'credit-$i', title: 'Title $i', guid: 'plex://movie/credit-$i'),
      ];
    }

    testWidgets('18 credits fit two rows on a TV, Down and Right reach the last title', (tester) async {
      final c = await _pumpPerson(tester, canvas: tvCanvas, titles: credits(18));
      final last = find.byKey(ValueKey('ng-person-title-${c.shown.last.item.globalKey}'));
      expect(tester.getRect(last).bottom, lessThan(tvCanvas.height * 2));
      expect(tester.getRect(last).right, lessThan(tvCanvas.width * 2));
      expect(find.byKey(const ValueKey('ng-person-next')), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(FocusManager.instance.primaryFocus!.debugLabel, endsWith('credit-1'));
      for (var i = 0; i < 8; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
      }
      expect(FocusManager.instance.primaryFocus!.debugLabel, endsWith('credit-17'));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(FocusManager.instance.primaryFocus!.debugLabel, endsWith('credit-16'));
    });

    testWidgets('Right reaches a short last column and Left scrolls back to the start', (tester) async {
      final c = await _pumpPerson(tester, canvas: tvCanvas, titles: credits(25));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      for (var i = 0; i < 12; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pumpAndSettle();
      }
      expect(FocusManager.instance.primaryFocus!.debugLabel, endsWith('credit-24'));
      final last = find.byKey(ValueKey('ng-person-title-${c.shown.last.item.globalKey}'));
      expect(tester.getRect(last).right, lessThan(tvCanvas.width * 2));
      for (var i = 0; i < 12; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
        await tester.pumpAndSettle();
      }
      expect(FocusManager.instance.primaryFocus!.debugLabel, endsWith('credit-0'));
      expect(tester.widget<GridView>(find.byType(GridView)).controller!.offset, 0);
    });

    testWidgets('paging buttons bring offscreen credits into view in both directions', (tester) async {
      final c = await _pumpPerson(tester, titles: credits(22));
      Finder poster(int i) => find.byKey(ValueKey('ng-person-title-${c.shown[i].item.globalKey}'));
      final previous = find.byKey(const ValueKey('ng-person-previous'));
      final next = find.byKey(const ValueKey('ng-person-next'));
      for (var i = 0; i < 3; i++) {
        await tester.tap(next);
        await tester.pumpAndSettle();
      }
      expect(tester.getRect(poster(21)).right, lessThan(boardCanvas.width * 2));
      expect(tester.getRect(poster(21)).left, greaterThan(0));
      for (var i = 0; i < 3; i++) {
        await tester.tap(previous);
        await tester.pumpAndSettle();
      }
      expect(tester.getRect(poster(0)).left, closeTo(NgPersonLayout.rowLeft * 2, 1));
    });

    testWidgets('wheel and drag scroll the credits and changing filters returns to the start', (tester) async {
      final items = credits(25);
      items[0] = items[0].copyWith(kind: MediaKind.show);
      final c = await _pumpPerson(tester, titles: items);
      final grid = find.byType(GridView);
      final scroll = tester.widget<GridView>(grid).controller!;
      await tester.sendEventToBinding(
        PointerScrollEvent(position: tester.getCenter(grid), scrollDelta: const Offset(0, 220)),
      );
      await tester.pumpAndSettle();
      final scrolled = scroll.offset;
      expect(scrolled, greaterThan(0));
      await tester.drag(grid, const Offset(-300, 0));
      await tester.pumpAndSettle();
      expect(scroll.offset, greaterThan(scrolled));
      await tester.tap(find.byKey(const ValueKey('ng-person-chip-shows')));
      await tester.pumpAndSettle();
      expect(c.shown, hasLength(1));
      expect(scroll.offset, 0);
      expect(find.byKey(const ValueKey('ng-person-next')), findsNothing);
    });

    testWidgets('the full biography opens, scrolls and closes without losing the titles', (tester) async {
      final bio = 'An actor. ' * 300 + 'Last credit.';
      await _pumpPerson(tester, bio: bio);
      await tester.tap(find.byKey(const ValueKey('ng-person-more')));
      await tester.pumpAndSettle();
      expect(find.text(bio), findsOneWidget);
      final position = Scrollable.of(tester.element(find.text(bio))).position;
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(position.pixels, greaterThan(0));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text(bio), findsNothing);
      expect(find.byKey(const ValueKey('row')), findsOneWidget);
    });

    testWidgets('focus starts on the first poster; Right moves along the row', (tester) async {
      await _pumpPerson(tester);
      final first = FocusManager.instance.primaryFocus;
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump(const Duration(milliseconds: 250));
      expect(FocusManager.instance.primaryFocus, isNot(first));
    });
  });
}
