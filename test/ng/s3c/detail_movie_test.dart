import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_rating.dart';
import 'package:plezy/navigation/ui_hooks.dart';
import 'package:plezy/ng/core/detail/ng_play_rule.dart';
import 'package:plezy/ng/tv/detail/ng_compare_sheet.dart';
import 'package:plezy/ng/tv/detail/ng_detail_route.dart';
import 'package:plezy/ng/tv/kit/ng_buttons.dart';
import 'package:plezy/ng/tv/kit/ng_rows.dart';
import 'package:plezy/ng/tv/onboarding/ng_onb_page.dart';

import '../kit/kit_board.dart' show loadNgFonts;
import 'detail_fixtures.dart';
import 's3c_board.dart';

Iterable<String?> _artOf(MediaItem item) sync* {
  yield item.artPath;
  yield item.clearLogoPath;
  for (final r in [...?item.roles, ...?item.directorRoles]) {
    yield r.thumbPath;
  }
}

Future<void> _pumpMovie(
  WidgetTester tester,
  ({MediaItem item, FakeDetailSource source}) fixture, {
  Size canvas = boardCanvas,
  FakeDetailActions? actions,
  DateTime? now,
  bool golden = false,
}) async {
  NgClock.debugNow = () => now ?? DateTime(2026, 12, 10, 20, 51);
  addTearDown(() => NgClock.debugNow = null);
  final art = fixture.item.artPath;
  await BoardArt.prepare(
    tester,
    [..._artOf(fixture.item), for (final r in fixture.source.relatedList) r.thumbPath],
    frosts: [?art],
  );
  await pumpCanvas(
    tester,
    NgDetailPage(item: fixture.item, source: fixture.source, actions: actions ?? FakeDetailActions()),
    canvas: canvas,
    golden: golden,
  );
  await tester.pump();
  await settleArt(tester);
}

void main() {
  setUpAll(() async {
    LocaleSettings.setLocaleSync(AppLocale.en);
    await loadNgFonts();
  });

  group('movie page goldens (S2 movie-*)', () {
    for (final canvas in [boardCanvas, tvCanvas]) {
      final suffix = canvas == boardCanvas ? '' : '-1200';

      testWidgets('movie-single$suffix', (tester) async {
        await _pumpMovie(tester, movieSingle(), canvas: canvas, golden: true);
        await expectCanvas('s3c-movie-single$suffix');
      });

      testWidgets('movie-versions$suffix', (tester) async {
        await _pumpMovie(tester, movieVersions(), canvas: canvas, now: DateTime(2026, 12, 10, 20, 53), golden: true);
        await expectCanvas('s3c-movie-versions$suffix');
      });

      testWidgets('movie-two4k$suffix', (tester) async {
        await _pumpMovie(tester, movieTwo4k(), canvas: canvas, now: DateTime(2026, 12, 10, 21, 4), golden: true);
        await expectCanvas('s3c-movie-two4k$suffix');
      });

      testWidgets('movie-four$suffix', (tester) async {
        await _pumpMovie(tester, movieFour(), canvas: canvas, now: DateTime(2026, 12, 10, 21, 7), golden: true);
        await expectCanvas('s3c-movie-four$suffix');
      });

      testWidgets('movie-more$suffix', (tester) async {
        await _pumpMovie(tester, movieVersions(), canvas: canvas, now: DateTime(2026, 12, 10, 20, 53), golden: true);
        await tester.tap(find.text('More'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        await expectCanvas('s3c-movie-more$suffix');
      });

      testWidgets('movie-compare$suffix', (tester) async {
        await _pumpMovie(tester, movieVersions(), canvas: canvas, now: DateTime(2026, 12, 10, 20, 53), golden: true);
        await tester.tap(find.text('Compare versions'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        await expectCanvas('s3c-movie-compare$suffix');
      });
    }
  });

  group('movie page behaviour', () {
    for (final (name, fixture) in [
      ('single', movieSingle),
      ('versions', movieVersions),
      ('two4k', movieTwo4k),
      ('four', movieFour),
      ('long audio', movieLongAudio),
    ]) {
      testWidgets('no play tile cuts its text ($name)', (tester) async {
        await _pumpMovie(tester, fixture());
        final texts = find.descendant(of: find.byType(NgPlayTile), matching: find.byType(RichText));
        expect(texts, findsWidgets);
        for (final e in texts.evaluate()) {
          final paragraph = e.renderObject! as RenderParagraph;
          expect(paragraph.didExceedMaxLines, isFalse, reason: (e.widget as RichText).text.toPlainText());
        }
      });
    }

    testWidgets('tracker scores join the facts line: the first two in the app\'s order', (tester) async {
      final fixture = movieSingle();
      fixture.source.community = const [
        MediaRatingSource(source: 'imdb', value: 7.9),
        MediaRatingSource(source: 'trakt', value: 8.6),
        MediaRatingSource(source: 'tmdb', value: 7.0),
      ];
      await _pumpMovie(tester, fixture);
      await tester.pump();
      expect(find.textContaining('IMDb'), findsWidgets);
      expect(find.textContaining('TMDB'), findsWidgets);
      expect(find.textContaining('Trakt'), findsNothing);
    });

    testWidgets('long sound formats keep their words: DD+, DTS-HD MA', (tester) async {
      await _pumpMovie(tester, movieLongAudio());
      expect(find.textContaining('DD+ 5.1'), findsOneWidget);
      expect(find.textContaining('DTS-HD MA 7.1'), findsWidgets);
    });

    testWidgets('More opens the More panel: no entries the pills have, focus on Play from the start, OK picks', (
      tester,
    ) async {
      final actions = FakeDetailActions();
      await _pumpMovie(tester, movieVersions(), actions: actions);
      await tester.tap(find.text('More'));
      await tester.pumpAndSettle();
      final s = t.ng.s3c.detail;
      expect(find.text(s.playFromStart), findsOneWidget);
      expect(find.text(s.sectionManage), findsOneWidget);
      expect(find.text('Mark as Watched'), findsNothing);
      expect(find.text('Play trailer'), findsNothing);
      expect(find.text('Add to Watchlist'), findsNothing);
      expect(find.text(s.copies(n: 3)), findsWidgets);
      expect(find.text(s.notRated), findsOneWidget);
      expect(
        FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<NgRow>()?.key,
        const ValueKey('ng-more-play_from_beginning'),
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(actions.calls, contains('menu:play_from_beginning'));
    });

    testWidgets('When I press Play shows for a copy with several versions and remembers the pick', (tester) async {
      final actions = FakeDetailActions();
      await _pumpMovie(tester, movieTwoVersions(), actions: actions);
      final s = t.ng.s3c.detail;
      await tester.tap(find.text(s.compare));
      await tester.pumpAndSettle();
      expect(find.text(s.whenPlay), findsOneWidget);
      expect(find.text(s.bestAvailable), findsOneWidget);
      await tester.tap(find.text(s.whenPlay));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Always 1080p'));
      await tester.pumpAndSettle();
      expect(actions.calls, contains('rule:always:1080p'));
      expect(find.textContaining('Always 1080p'), findsOneWidget);
    });

    testWidgets('Play starts on the last choice when the title\'s rule says so', (tester) async {
      final actions = FakeDetailActions()
        ..saved = 1
        ..rule = NgPlayRule.last;
      await _pumpMovie(tester, movieTwoVersions(), actions: actions);
      await tester.pump();
      expect(FocusManager.instance.primaryFocus?.debugLabel, contains('two-versions'));
      expect(FocusManager.instance.primaryFocus?.debugLabel, endsWith('#1'));
    });

    testWidgets('Play ignores the remembered version while the rule is best available', (tester) async {
      final actions = FakeDetailActions()..saved = 1;
      await _pumpMovie(tester, movieTwoVersions(), actions: actions);
      await tester.pump();
      expect(FocusManager.instance.primaryFocus?.debugLabel, endsWith('#0'));
    });

    testWidgets('Play starts on the resolution the title always plays', (tester) async {
      final actions = FakeDetailActions()..rule = const NgPlayRule.always('1080p');
      await _pumpMovie(tester, movieTwoVersions(), actions: actions);
      await tester.pump();
      expect(FocusManager.instance.primaryFocus?.debugLabel, endsWith('#1'));
    });

    testWidgets('When I press Play shows across copies of different resolutions', (tester) async {
      await _pumpMovie(tester, movieVersions());
      await tester.tap(find.text(t.ng.s3c.detail.compare));
      await tester.pumpAndSettle();
      expect(find.text(t.ng.s3c.detail.whenPlay), findsOneWidget);
    });

    testWidgets('one tile per copy, best first, 3D last; focus starts on the copy in progress', (tester) async {
      await _pumpMovie(tester, movieVersions());
      final tiles = ['Resume 4K', 'Play', 'Play 3D'];
      final xs = [for (final t in tiles) tester.getTopLeft(find.text(t)).dx];
      expect(xs, orderedEquals([...xs]..sort()));
      final focused = FocusManager.instance.primaryFocus;
      expect(focused?.debugLabel, contains('av-4k'));
    });

    testWidgets('3D is never where focus starts, even with nothing in progress', (tester) async {
      await _pumpMovie(tester, movieFour());
      expect(FocusManager.instance.primaryFocus?.debugLabel, contains('ww-remux'));
    });

    testWidgets('OK on a tile plays that copy and version', (tester) async {
      final actions = FakeDetailActions();
      await _pumpMovie(tester, movieVersions(), actions: actions);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pump(const Duration(milliseconds: 200));
      expect(actions.calls, contains(startsWith('play ')));
      expect(actions.calls.last, contains('av-hd'));
    });

    testWidgets('Mark watched toggles in place and marks every copy', (tester) async {
      final actions = FakeDetailActions();
      await _pumpMovie(tester, movieVersions(), actions: actions);
      await tester.tap(find.text('Mark watched'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('Watched'), findsOneWidget);
      expect(actions.calls, contains('watched true 3'));
    });

    testWidgets('Watchlist toggles, and goes back when the change fails', (tester) async {
      final actions = FakeDetailActions()..watchlistResult = false;
      await _pumpMovie(tester, movieSingle(), actions: actions);
      await tester.tap(find.text('Watchlist'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(actions.calls, contains('watchlist true'));
      expect(find.text('Watchlist'), findsOneWidget);
      expect(find.text('In watchlist'), findsNothing);
    });

    testWidgets('a single copy shows no Compare pill and no last-played line', (tester) async {
      await _pumpMovie(tester, movieSingle());
      expect(find.text('Compare versions'), findsNothing);
      expect(find.textContaining('Last played'), findsNothing);
      expect(find.text('Play'), findsOneWidget);
      expect(find.textContaining('Dolby Digital 5.1'), findsOneWidget);
      expect(find.textContaining('1080p'), findsNothing);
    });

    testWidgets('Compare versions lists every version and plays the chosen one', (tester) async {
      final actions = FakeDetailActions();
      await _pumpMovie(tester, movieVersions(), actions: actions);
      await tester.tap(find.text('Compare versions'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(NgCompareSheet), findsOneWidget);
      expect(find.text('Needs 3D TV'), findsNWidgets(2));
      expect(find.text('76.5 GB · 63 Mbps'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(actions.calls.last, contains('av-4k'));
      expect(find.byType(NgCompareSheet), findsNothing);
    });

    testWidgets('tiles and pills start at x 51 and right-hand things follow the canvas', (tester) async {
      await _pumpMovie(tester, movieVersions(), canvas: tvCanvas);
      // The capture draws the canvas at 2x: halve global positions to get dp.
      expect(tester.getTopLeft(find.text('Resume 4K')).dx / 2, greaterThan(51 + 14));
      expect(tester.getTopLeft(find.text('Trailer')).dx / 2, greaterThan(51));
      final clock = tester.getTopRight(find.byType(NgClock));
      expect(clock.dx / 2, closeTo(tvCanvas.width - 48, 0.5));
    });

    testWidgets('the route seam opens the page for movies only', (tester) async {
      final movie = movieSingle().item;
      expect(buildNgDetailRoute(DetailRouteRequest(metadata: movie)), isNotNull);
      expect(buildNgDetailRoute(DetailRouteRequest(metadata: movie, isOffline: true)), isNull);
    });
  });
}
