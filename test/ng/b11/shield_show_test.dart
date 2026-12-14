import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/ng/tv/detail/ng_detail_parts.dart';
import 'package:plezy/ng/tv/detail/ng_detail_route.dart';
import 'package:plezy/ng/tv/detail/ng_detail_scrim.dart';
import 'package:plezy/ng/tv/onboarding/ng_onb_page.dart';

import '../../test_helpers/media_items.dart';
import '../kit/kit_board.dart' show loadNgFonts;
import '../s3c/detail_fixtures.dart';
import '../s3c/s3c_board.dart';

/// Nick's Shield notes of 12-12 (points 5 to 8 and 10): the show page resumes, opens on the right season, runs on into
/// the next one, plays on OK; the synopsis is a stop that expands; Right at the end of a strip holds.
const _long =
    'In a shock development struggling English Premier League team AFC Richmond hires American football coach Ted '
    'Lasso as its new manager, despite his total lack of experience in soccer. Ted must win over a sceptical club, '
    'an unforgiving press and a squad that does not believe in him, one biscuit and one awkward press conference at '
    'a time, while the owner plots in the background and the captain refuses to speak.';

({MediaItem item, FakeDetailSource source}) _fixture({
  int? resume,
  bool nextSeason = true,
  int watchedUpTo = 3,
  String? summary,
}) {
  final base = showBoard();
  final eps = base.source.episodesBySeason['ted-s2']!;
  final edited = [
    for (final e in eps)
      e.index == resume
          ? e.copyWith(viewOffsetMs: 12 * 60000)
          : (e.index ?? 0) <= watchedUpTo
          ? e.copyWith(viewCount: 1)
          : e.copyWith(viewCount: 0),
  ];
  final s3 = [
    for (var i = 1; i <= 3; i++)
      testMediaItem(
        id: 'ted-s3e$i',
        kind: MediaKind.episode,
        title: 'Third $i',
        index: i,
        parentIndex: 3,
        parentId: 'ted-s3',
        grandparentTitle: 'Ted Lasso',
        durationMs: 30 * 60000,
        thumbPath: 'art:ted-s2e1.jpg',
        serverId: 's1',
      ),
  ];
  final deck = resume != null ? edited[resume - 1] : edited[watchedUpTo];
  return (
    item: base.item.copyWith(summary: summary ?? base.item.summary),
    source: FakeDetailSource(
      extrasList: [boardTrailer()],
      watchlist: false,
      seasonsList: base.source.seasonsList,
      episodesBySeason: {'ted-s2': edited, if (nextSeason) 'ted-s3': s3},
      onDeckItem: deck,
    ),
  );
}

Future<FakeDetailActions> _pump(
  WidgetTester tester,
  ({MediaItem item, FakeDetailSource source}) fixture, {
  Size canvas = boardCanvas,
}) async {
  final actions = FakeDetailActions();
  NgClock.debugNow = () => DateTime(2026, 12, 10, 20, 55);
  addTearDown(() => NgClock.debugNow = null);
  await BoardArt.prepare(
    tester,
    [
      fixture.item.artPath,
      fixture.item.clearLogoPath,
      for (final e in fixture.source.episodesBySeason.values.expand((x) => x)) e.thumbPath,
    ],
    frosts: [fixture.item.artPath!],
  );
  await pumpCanvas(
    tester,
    NgDetailPage(item: fixture.item, source: fixture.source, actions: actions),
    canvas: canvas,
  );
  await tester.pump();
  await settleArt(tester);
  return actions;
}

Future<void> _key(WidgetTester tester, LogicalKeyboardKey key, {int times = 1}) async {
  for (var i = 0; i < times; i++) {
    await tester.sendKeyEvent(key);
    await tester.pump(const Duration(milliseconds: 300));
  }
}

String? _focusedEpisode() =>
    FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<NgEpisodeCard>()?.episode.id;

void main() {
  setUpAll(() async {
    LocaleSettings.setLocaleSync(AppLocale.en);
    await loadNgFonts();
  });

  group('5: Resume or Next, the right season, on into the next', () {
    testWidgets('a partly watched episode: the primary says Resume with the time left, the strip starts on it', (
      tester,
    ) async {
      await _pump(tester, _fixture(resume: 5));
      expect(find.text('Resume S2 E5'), findsOneWidget);
      expect(find.textContaining('left'), findsWidgets);
      // The strip is scrolled to that episode: its card sits at the content edge, E4 peeks before it.
      expect(tester.getTopLeft(find.text('5 · Rainbow')).dx / 2, closeTo(92, 0.5));
    });

    testWidgets('a show with watched episodes and nothing partly watched: Next, for the one after the last watched', (
      tester,
    ) async {
      await _pump(tester, _fixture(watchedUpTo: 5));
      expect(find.text('Next S2 E6'), findsOneWidget);
      expect(find.text('Play S2 E6'), findsNothing);
      expect(tester.getTopLeft(find.text('6 · The Signal')).dx / 2, closeTo(92, 0.5));
    });

    testWidgets('a show not started keeps Play', (tester) async {
      await _pump(tester, _fixture(watchedUpTo: 0));
      expect(find.text('Play S2 E1'), findsOneWidget);
    });

    testWidgets('the strip continues into the next season behind a divider named for it', (tester) async {
      await _pump(tester, _fixture(watchedUpTo: 10));
      // E11 first, E12 last of the season; Right once more crosses into Season 3.
      expect(_focusedEpisode(), isNull);
      await _key(tester, LogicalKeyboardKey.arrowDown, times: 3);
      expect(_focusedEpisode(), 'ted-s2e11');
      await _key(tester, LogicalKeyboardKey.arrowRight);
      expect(_focusedEpisode(), 'ted-s2e12');
      await _key(tester, LogicalKeyboardKey.arrowRight);
      expect(_focusedEpisode(), 'ted-s3e1', reason: 'the divider is not a stop; the next season goes on');
      expect(find.byKey(const ValueKey('ng-divider-s1:ted-s3')), findsOneWidget);
      expect(
        find.descendant(of: find.byKey(const ValueKey('ng-divider-s1:ted-s3')), matching: find.text('Season 3')),
        findsOneWidget,
      );
      await _key(tester, LogicalKeyboardKey.arrowRight, times: 2);
      expect(_focusedEpisode(), 'ted-s3e3');
    });
  });

  group('6: OK on an episode card plays it', () {
    testWidgets('OK plays the episode (the strip never opens its page); hold OK opens the menu', (tester) async {
      final actions = await _pump(tester, _fixture(resume: 5));
      await _key(tester, LogicalKeyboardKey.arrowDown, times: 3);
      await _key(tester, LogicalKeyboardKey.arrowRight);
      expect(_focusedEpisode(), 'ted-s2e6');
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pump(const Duration(milliseconds: 100));
      expect(actions.calls.last, 'episode ted-s2e6');
      expect(actions.calls.where((c) => c.startsWith('openEpisode')), isEmpty);
      // Hold OK: Down now, the 500 ms hold fires the menu, Up is swallowed.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.select);
      await tester.pump(const Duration(milliseconds: 700));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.select);
      await tester.pump(const Duration(milliseconds: 100));
      expect(actions.calls, contains('menu'));
      expect(actions.calls.last, isNot('episode ted-s2e6x'));
    });

    testWidgets('a partly watched episode plays through the same call (the app resumes it)', (tester) async {
      final actions = await _pump(tester, _fixture(resume: 5));
      await _key(tester, LogicalKeyboardKey.arrowDown, times: 3);
      expect(_focusedEpisode(), 'ted-s2e5');
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pump(const Duration(milliseconds: 100));
      expect(actions.calls.last, 'episode ted-s2e5');
    });
  });

  group('7 and 8: the synopsis', () {
    testWidgets('three lines of synopsis, and the buttons sit 18 dp under it', (tester) async {
      await _pump(tester, _fixture(summary: _long));
      final text = tester.getRect(
        find.descendant(of: find.byKey(const ValueKey('synopsis')), matching: find.byType(Text)),
      );
      expect(text.height / 2, closeTo(54, 1), reason: 'three 18 dp lines');
      final tile = tester.getRect(find.byKey(const ValueKey('actions')));
      expect((tile.top - text.bottom) / 2, greaterThanOrEqualTo(17), reason: 'room before the button row');
    });

    testWidgets('Up from the buttons reaches the synopsis; OK opens the full text; Back closes it', (tester) async {
      await _pump(tester, _fixture(summary: _long));
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ng-show-play');
      await _key(tester, LogicalKeyboardKey.arrowUp);
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ng-show-synopsis');
      expect(find.byKey(const ValueKey('ng-synopsis-panel')), findsNothing);
      final scrim = tester.widget<AnimatedOpacity>(
        find.descendant(of: find.byType(NgDetailScrimLayer), matching: find.byType(AnimatedOpacity)),
      );
      expect(scrim.opacity, 0, reason: 'the synopsis is part of the top area: the art is not dimmed');
      await _key(tester, LogicalKeyboardKey.select);
      expect(find.byKey(const ValueKey('ng-synopsis-panel')), findsOneWidget);
      expect(find.textContaining('the captain refuses to speak.'), findsOneWidget, reason: 'the whole text');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const ValueKey('ng-synopsis-panel')), findsNothing);
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ng-show-synopsis');
      // Down goes back to the buttons.
      await _key(tester, LogicalKeyboardKey.arrowDown);
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ng-show-play');
    });

    testWidgets('while the panel is open Down does not leave it', (tester) async {
      await _pump(tester, _fixture(summary: _long));
      await _key(tester, LogicalKeyboardKey.arrowUp);
      await _key(tester, LogicalKeyboardKey.select);
      await _key(tester, LogicalKeyboardKey.arrowDown);
      await _key(tester, LogicalKeyboardKey.arrowRight);
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ng-show-synopsis');
      expect(find.byKey(const ValueKey('ng-synopsis-panel')), findsOneWidget);
    });
  });

  group('10: Right and Left at the end of a row hold', () {
    testWidgets('the last episode card: Right stays; the first: Left stays (no next season)', (tester) async {
      await _pump(tester, _fixture(nextSeason: false, watchedUpTo: 9));
      await _key(tester, LogicalKeyboardKey.arrowDown, times: 3);
      expect(_focusedEpisode(), isNotNull);
      await _key(tester, LogicalKeyboardKey.arrowRight, times: 6);
      expect(_focusedEpisode(), 'ted-s2e12');
      await _key(tester, LogicalKeyboardKey.arrowRight, times: 3);
      expect(_focusedEpisode(), 'ted-s2e12', reason: 'never down a row');
      await _key(tester, LogicalKeyboardKey.arrowLeft, times: 12);
      expect(_focusedEpisode(), isNotNull);
      final first = _focusedEpisode();
      await _key(tester, LogicalKeyboardKey.arrowLeft, times: 3);
      expect(_focusedEpisode(), first);
    });

    testWidgets('the cast row holds at its ends on the 675 canvas', (tester) async {
      await _pump(tester, _fixture(nextSeason: false), canvas: tvCanvas);
      await _key(tester, LogicalKeyboardKey.arrowDown, times: 4);
      Widget? person() => FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<NgPersonTile>();
      expect(person(), isNotNull, reason: 'Down x3 reaches the cast row');
      await _key(tester, LogicalKeyboardKey.arrowRight, times: 8);
      expect(person(), isNotNull, reason: 'Right at the end stays on the cast row');
      await _key(tester, LogicalKeyboardKey.arrowLeft, times: 8);
      expect(person(), isNotNull, reason: 'Left at the start stays on the cast row');
    });
  });
}
