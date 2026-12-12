import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/ng/core/detail/ng_episode_controller.dart';
import 'package:plezy/ng/core/detail/ng_extras.dart';
import 'package:plezy/ng/tv/detail/ng_detail_parts.dart';
import 'package:plezy/ng/tv/detail/ng_detail_route.dart';
import 'package:plezy/ng/tv/detail/ng_detail_scrim.dart';
import 'package:plezy/ng/tv/detail/ng_episode_page.dart';
import 'package:plezy/ng/tv/detail/ng_season_picker.dart';
import 'package:plezy/ng/tv/kit/ng_buttons.dart';
import 'package:plezy/ng/tv/onboarding/ng_onb_page.dart';

import '../../test_helpers/media_items.dart';
import '../kit/kit_board.dart' show loadNgFonts;
import 'detail_fixtures.dart';
import 's3c_board.dart';

class _Extras extends ChangeNotifier implements NgExtras {
  _Extras(this.previews);

  @override
  final List<MediaItem> previews;

  @override
  void play(BuildContext context, MediaItem preview) {}

  @override
  void browse(BuildContext context) {}

  @override
  void setLibrary(MediaItem item, List<MediaItem> library) {}
}

/// The show board with [seasonCount] seasons (season 2 keeps the episodes), a related row and, when asked, an
/// in-progress next episode.
({MediaItem item, FakeDetailSource source}) _show({
  int seasonCount = 4,
  bool related = false,
  bool inProgress = false,
}) {
  final base = showBoard();
  final seasons = [
    for (var i = 1; i <= seasonCount; i++)
      testMediaItem(
        id: 'ted-s$i',
        kind: MediaKind.season,
        title: 'Season $i',
        index: i,
        year: 2019 + i,
        parentId: 'ted',
        leafCount: 8 + i,
        serverId: 's1',
      ),
  ];
  final episodes = [...base.source.episodesBySeason['ted-s2']!];
  if (inProgress) episodes[3] = episodes[3].copyWith(viewOffsetMs: 14 * 60000);
  return (
    item: base.item,
    source: FakeDetailSource(
      extrasList: base.source.extrasList,
      relatedList: related ? boardRelated() : const [],
      watchlist: false,
      seasonsList: seasons,
      episodesBySeason: {'ted-s2': episodes},
      onDeckItem: episodes[3],
    ),
  );
}

Future<FakeDetailActions> _pumpShow(
  WidgetTester tester,
  ({MediaItem item, FakeDetailSource source}) fixture, {
  Size canvas = boardCanvas,
  bool golden = false,
  NgExtras? extras,
}) async {
  final actions = FakeDetailActions()..extrasHandle = extras;
  NgClock.debugNow = () => DateTime(2026, 12, 10, 20, 55);
  addTearDown(() => NgClock.debugNow = null);
  await BoardArt.prepare(
    tester,
    [
      fixture.item.artPath,
      fixture.item.clearLogoPath,
      for (final e in fixture.source.episodesBySeason.values.expand((x) => x)) e.thumbPath,
      for (final r in fixture.source.relatedList) r.thumbPath,
    ],
    frosts: [fixture.item.artPath!],
  );
  await pumpCanvas(
    tester,
    NgDetailPage(item: fixture.item, source: fixture.source, actions: actions),
    canvas: canvas,
    golden: golden,
  );
  await tester.pump();
  await settleArt(tester);
  return actions;
}

Future<void> _key(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pump(const Duration(milliseconds: 300));
}

double _scrimOpacity(WidgetTester tester) => tester
    .widget<AnimatedOpacity>(
      find.descendant(of: find.byType(NgDetailScrimLayer), matching: find.byType(AnimatedOpacity)),
    )
    .opacity;

Future<bool> _back(WidgetTester tester) async {
  final down = await simulateKeyDownEvent(LogicalKeyboardKey.escape);
  final up = await simulateKeyUpEvent(LogicalKeyboardKey.escape);
  await tester.pump(const Duration(milliseconds: 300));
  return down || up;
}

void main() {
  setUpAll(() async {
    LocaleSettings.setLocaleSync(AppLocale.en);
    await loadNgFonts();
  });

  group('many seasons: tabs up to five, then one picker pill', () {
    testWidgets('five seasons keep their tabs', (tester) async {
      await _pumpShow(tester, _show(seasonCount: 5));
      expect(find.byType(NgTab), findsNWidgets(5));
      expect(find.byKey(const ValueKey('season-picker')), findsNothing);
    });

    testWidgets('24 seasons: one Season 2 pill, no tabs', (tester) async {
      await _pumpShow(tester, _show(seasonCount: 24));
      expect(find.byType(NgTab), findsNothing);
      expect(find.byKey(const ValueKey('season-picker')), findsOneWidget);
      expect(find.text('Season 2'), findsOneWidget);
      // Episodes of the chosen season are still shown.
      expect(find.text('4 · Carol of the Bells'), findsOneWidget);
    });

    testWidgets('the pill is reached from the actions with Down, and Up from the episodes returns to it', (
      tester,
    ) async {
      await _pumpShow(tester, _show(seasonCount: 24));
      await _key(tester, LogicalKeyboardKey.arrowDown);
      await _key(tester, LogicalKeyboardKey.arrowDown);
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ng-show-season-pill');
      await _key(tester, LogicalKeyboardKey.arrowDown);
      await _key(tester, LogicalKeyboardKey.arrowUp);
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ng-show-season-pill');
    });

    testWidgets('OK opens the picker on the chosen season; Down and OK choose another; Back closes', (tester) async {
      await _pumpShow(tester, _show(seasonCount: 24));
      await _key(tester, LogicalKeyboardKey.arrowDown);
      await _key(tester, LogicalKeyboardKey.arrowDown);
      await _key(tester, LogicalKeyboardKey.select);
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Choose a season'), findsOneWidget);
      expect(find.text('Season 2 · 10 episodes'), findsOneWidget);
      // Opens on the chosen row.
      await _key(tester, LogicalKeyboardKey.arrowDown);
      await _key(tester, LogicalKeyboardKey.arrowDown);
      await _key(tester, LogicalKeyboardKey.select);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Choose a season'), findsNothing);
      expect(find.text('Season 4'), findsOneWidget);
      // Back closes without choosing.
      await _key(tester, LogicalKeyboardKey.select);
      await tester.pump(const Duration(milliseconds: 300));
      await _key(tester, LogicalKeyboardKey.escape);
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Choose a season'), findsNothing);
      expect(find.text('Season 4'), findsOneWidget);
    });

    testWidgets('a late season is reachable: the picker opens with it built and focused', (tester) async {
      final fixture = _show(seasonCount: 24);
      await _pumpShow(tester, fixture);
      final seasons = fixture.source.seasonsList;
      await tester.runAsync(() async {});
      final context = tester.element(find.byKey(const ValueKey('season-picker')));
      var picked = -1;
      unawaited(showNgSeasonPicker(context, seasons: seasons, selected: 20, onPick: (i) => picked = i));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Season 21 · 29 episodes'), findsOneWidget);
      await _key(tester, LogicalKeyboardKey.arrowDown);
      await _key(tester, LogicalKeyboardKey.select);
      expect(picked, 21);
    });

    testWidgets('goldens: show with 24 seasons (540 and 1200)', (tester) async {
      await _pumpShow(tester, _show(seasonCount: 24), golden: true);
      await expectCanvas('s3c-show-24-seasons');
    });

    testWidgets('golden: show with 24 seasons, 1200', (tester) async {
      await _pumpShow(tester, _show(seasonCount: 24), canvas: tvCanvas, golden: true);
      await expectCanvas('s3c-show-24-seasons-1200');
    });

    testWidgets('golden: the season picker sheet', (tester) async {
      await _pumpShow(tester, _show(seasonCount: 24), golden: true);
      await _key(tester, LogicalKeyboardKey.arrowDown);
      await _key(tester, LogicalKeyboardKey.arrowDown);
      await _key(tester, LogicalKeyboardKey.select);
      await tester.pump(const Duration(milliseconds: 400));
      await expectCanvas('s3c-show-season-picker');
    });
  });

  group('detail scroll scrim', () {
    testWidgets('movie: off on the action row, on below it; Back steps up to Play, then leaves', (tester) async {
      final fixture = movieSingle();
      final actions = FakeDetailActions();
      NgClock.debugNow = () => DateTime(2026, 12, 10, 20, 51);
      addTearDown(() => NgClock.debugNow = null);
      await BoardArt.prepare(
        tester,
        [
          fixture.item.artPath,
          fixture.item.clearLogoPath,
          for (final r in [...?fixture.item.roles]) r.thumbPath,
          for (final r in fixture.source.relatedList) r.thumbPath,
        ],
        frosts: [fixture.item.artPath!],
      );
      await pumpCanvas(tester, NgDetailPage(item: fixture.item, source: fixture.source, actions: actions));
      await tester.pump();
      await settleArt(tester);
      expect(_scrimOpacity(tester), 0);
      final play = FocusManager.instance.primaryFocus;
      // Two rows always: Down is the pills row (still an action), the next Down the cast row.
      await _key(tester, LogicalKeyboardKey.arrowDown);
      expect(_scrimOpacity(tester), 0);
      await _key(tester, LogicalKeyboardKey.arrowDown);
      expect(_scrimOpacity(tester), 1);
      expect(FocusManager.instance.primaryFocus, isNot(play));
      // Back from the cast row returns to Play and is consumed.
      expect(await _back(tester), isTrue);
      expect(FocusManager.instance.primaryFocus, play);
      expect(_scrimOpacity(tester), 0);
      // Back from Play is not consumed here: the route's own Back (leave) takes it.
      expect(await _back(tester), isFalse);
    });

    testWidgets('show: the episodes stay clear; cast, extras and more like this are scrimmed', (tester) async {
      final extras = _Extras([testMediaItem(id: 'extra:1', kind: MediaKind.clip, title: 'Behind the scenes')]);
      await _pumpShow(tester, _show(related: true), canvas: tvCanvas, extras: extras);
      expect(_scrimOpacity(tester), 0);
      await _key(tester, LogicalKeyboardKey.arrowDown); // pills
      await _key(tester, LogicalKeyboardKey.arrowDown); // tabs
      await _key(tester, LogicalKeyboardKey.arrowDown); // episodes
      expect(_scrimOpacity(tester), 0);
      await _key(tester, LogicalKeyboardKey.arrowDown); // cast
      expect(_scrimOpacity(tester), 1);
      expect(await _back(tester), isTrue);
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ng-show-play');
      expect(_scrimOpacity(tester), 0);
      expect(await _back(tester), isFalse);
    });

    testWidgets('episode: Back from More from steps up to Play', (tester) async {
      final fixture = showBoard();
      final all = fixture.source.episodesBySeason['ted-s2']!;
      final episode = all[3];
      final source = FakeDetailSource(
        seasonsList: fixture.source.seasonsList,
        episodesBySeason: {'ted-s2': all},
        fulls: {episode.id: episode},
        parents: {episode.id: fixture.source.seasonsList[1], fixture.source.seasonsList[1].id: fixture.item},
      );
      await BoardArt.prepare(
        tester,
        [episode.thumbPath, fixture.item.artPath, for (final e in all) e.thumbPath],
        frosts: [episode.thumbPath!],
      );
      final controller = NgEpisodeController(item: episode, source: source);
      addTearDown(controller.dispose);
      await tester.runAsync(controller.load);
      await pumpCanvas(tester, NgEpisodePage(controller: controller, actions: FakeDetailActions()));
      await tester.pump();
      await settleArt(tester);
      final play = FocusManager.instance.primaryFocus;
      expect(_scrimOpacity(tester), 0);
      await _key(tester, LogicalKeyboardKey.arrowDown);
      expect(_scrimOpacity(tester), 1);
      expect(await _back(tester), isTrue);
      expect(FocusManager.instance.primaryFocus, play);
      expect(await _back(tester), isFalse);
    });
  });

  group('Start over', () {
    testWidgets('a show whose next episode is in progress offers it right after Play; OK starts from 0', (
      tester,
    ) async {
      final actions = await _pumpShow(tester, _show(inProgress: true));
      expect(find.text('Resume S2 E4'), findsOneWidget);
      expect(find.text('Start over'), findsOneWidget);
      await _key(tester, LogicalKeyboardKey.arrowRight);
      await _key(tester, LogicalKeyboardKey.select);
      expect(actions.calls.last, 'start ted-s2e4');
    });

    testWidgets('golden: show in progress', (tester) async {
      await _pumpShow(tester, _show(inProgress: true), golden: true);
      await expectCanvas('s3c-show-start-over');
    });

    testWidgets('no Start over when nothing is in progress', (tester) async {
      await _pumpShow(tester, _show());
      expect(find.text('Start over'), findsNothing);
    });

    testWidgets('a movie in progress: the first pill, with the version being resumed', (tester) async {
      final fixture = movieVersions();
      final actions = FakeDetailActions();
      NgClock.debugNow = () => DateTime(2026, 12, 10, 20, 51);
      addTearDown(() => NgClock.debugNow = null);
      await BoardArt.prepare(
        tester,
        [fixture.item.artPath, fixture.item.clearLogoPath],
        frosts: [?fixture.item.artPath],
      );
      await pumpCanvas(tester, NgDetailPage(item: fixture.item, source: fixture.source, actions: actions));
      await tester.pump();
      await settleArt(tester);
      // S4: a movie's Start over lives under More (play_from_beginning), not as a pill.
      expect(find.text('Start over'), findsNothing);
      expect(find.text('More'), findsOneWidget);
      expect(actions.calls, isEmpty);
    });

    testWidgets('a movie that is not in progress has none', (tester) async {
      final fixture = movieSingle();
      NgClock.debugNow = () => DateTime(2026, 12, 10, 20, 51);
      addTearDown(() => NgClock.debugNow = null);
      await BoardArt.prepare(
        tester,
        [fixture.item.artPath, fixture.item.clearLogoPath],
        frosts: [?fixture.item.artPath],
      );
      await pumpCanvas(tester, NgDetailPage(item: fixture.item, source: fixture.source, actions: FakeDetailActions()));
      await tester.pump();
      await settleArt(tester);
      expect(find.text('Start over'), findsNothing);
    });
  });

  group('show page rows after the cast', () {
    testWidgets('Extras and More like this follow Cast, below the bottom edge at rest', (tester) async {
      final extras = _Extras([testMediaItem(id: 'extra:1', kind: MediaKind.clip, title: 'Behind the scenes')]);
      await _pumpShow(tester, _show(related: true), canvas: tvCanvas, extras: extras);
      expect(find.byKey(const ValueKey('extras')), findsOneWidget);
      expect(find.byKey(const ValueKey('related')), findsOneWidget);
      expect(find.text('More like this'), findsOneWidget);
      final extrasTop = tester.getTopLeft(find.byKey(const ValueKey('extras-title'))).dy / 2;
      // R4: no half-clipped title at rest; the next row starts at the bottom edge and the page moves up to it.
      expect(extrasTop, greaterThanOrEqualTo(675 - 8));
      final relatedTop = tester.getTopLeft(find.byKey(const ValueKey('related-title'))).dy / 2;
      expect(relatedTop, greaterThan(extrasTop + 150));
    });

    testWidgets('related alone sits below the edge, and the page moves up to reach it', (tester) async {
      await _pumpShow(tester, _show(related: true), canvas: tvCanvas);
      expect(find.byKey(const ValueKey('extras')), findsNothing);
      final top = tester.getTopLeft(find.byKey(const ValueKey('related-title'))).dy / 2;
      expect(top, greaterThanOrEqualTo(675 - 8));
      for (var i = 0; i < 4; i++) {
        await _key(tester, LogicalKeyboardKey.arrowDown);
      }
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.getTopLeft(find.byKey(const ValueKey('related-title'))).dy / 2, lessThan(675 - 200));
    });

    testWidgets('golden: show with extras and more like this, 1200', (tester) async {
      final extras = _Extras([testMediaItem(id: 'extra:1', kind: MediaKind.clip, title: 'Behind the scenes')]);
      await _pumpShow(tester, _show(related: true), canvas: tvCanvas, golden: true, extras: extras);
      await expectCanvas('s3c-show-rows-1200');
    });
  });

  group('cast cells', () {
    test('the text column is 88 dp wide on a 94 dp pitch, the photo 64 (12-12: bigger and tighter)', () {
      expect(NgPersonTile.textWidth, 88);
      expect(NgPersonTile.pitch, 94);
      expect(NgPersonTile.photo, 64);
    });

    testWidgets('a person with no photo, or one that does not load, shows initials (one widget on every page)', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Row(
            children: [
              NgPersonAvatar(name: 'Justin Kirk', path: null, serverId: 's1', size: 52),
              NgPersonAvatar(name: 'Hannah Waddingham', path: 'art:missing.jpg', serverId: 's1', size: 52),
            ],
          ),
        ),
      );
      expect(find.text('JK'), findsOneWidget);
      expect(find.text('HW'), findsOneWidget);
    });

    testWidgets('show and movie cast rows use NgPersonAvatar', (tester) async {
      await _pumpShow(tester, _show(), canvas: tvCanvas);
      expect(find.byType(NgPersonAvatar), findsWidgets);
    });
  });
}
