import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_rating.dart';
import 'package:plezy/navigation/ui_hooks.dart';
import 'package:plezy/widgets/media_scroll_behavior.dart';
import 'package:plezy/ng/core/detail/ng_detail_controller.dart';
import 'package:plezy/ng/core/detail/ng_play_rule.dart';
import 'package:plezy/ng/tv/detail/ng_compare_sheet.dart';
import 'package:plezy/ng/tv/detail/ng_detail_parts.dart' show NgDot;
import 'package:plezy/ng/tv/detail/ng_detail_route.dart';
import 'package:plezy/ng/core/detail/ng_versions.dart';
import 'package:plezy/ng/tv/detail/ng_more_panel.dart';
import 'package:plezy/ng/tv/detail/ng_version_pick.dart';
import 'package:plezy/ng/tv/kit/ng_buttons.dart';
import 'package:plezy/ng/tv/kit/ng_rows.dart';
import 'package:plezy/ng/tv/onboarding/ng_onb_page.dart';
import 'package:plezy/utils/platform_detector.dart';
import 'package:plezy/widgets/app_bar_back_button.dart';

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
    ScrollConfiguration(
      behavior: const MediaScrollBehavior(),
      child: NgDetailPage(item: fixture.item, source: fixture.source, actions: actions ?? FakeDetailActions()),
    ),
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

    // What each app-menu value is called in the More panel: the words say what Keith's menu does for it.
    // 'play_version' opens his version and quality picker, so it must never be named after tracks.
    final moreWords = <String, String>{
      'play_from_beginning': t.ng.s3c.detail.playFromStart,
      'play_version': t.videoControls.versionQualityButton,
      'play_external': t.ng.s3c.detail.playOtherApp,
      'rate': t.mediaMenu.rate,
      'edit_metadata': t.ng.s3c.detail.editDetails,
      'refresh_metadata': t.ng.s3c.detail.refreshMetadata,
      'quick_tag': t.ng.s3c.detail.quickTag,
      'match': 'Fix Match',
      'show_link': t.ng.s3c.detail.shareLink,
      'show_watch_link': 'Show watch link',
      'fileinfo': t.ng.s3c.detail.fileInfo,
      'download': t.ng.s3c.detail.downloadHere,
      'toggle_watchlist': 'Add to Watchlist',
      'add_to': t.ng.s3c.detail.addToList,
      'delete_media': 'Delete movie from server',
    };

    testWidgets('every More item says what it opens and hands its own value to the menu', (tester) async {
      final actions = FakeDetailActions();
      await _pumpMovie(tester, movieVersions(), actions: actions);
      final values = [for (final c in actions.menuChoices) c.value];
      for (final value in values) {
        await tester.tap(find.text('More'));
        await tester.pumpAndSettle();
        final row = find.byKey(ValueKey('ng-more-$value'));
        if (actions.lastMore!.onPage.contains(value)) {
          expect(row, findsNothing, reason: '$value is a button on the page');
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pumpAndSettle();
          continue;
        }
        expect(row, findsOneWidget, reason: value);
        final word = moreWords[value];
        expect(word, isNotNull, reason: 'no expected label for $value');
        expect(
          find.descendant(of: row, matching: find.text(word!)),
          findsOneWidget,
          reason: value,
        );
        // Not named after audio or subtitles: those open from the page's own pill.
        expect(
          find.descendant(of: row, matching: find.textContaining(RegExp('subtitle', caseSensitive: false))),
          findsNothing,
        );
        await tester.tap(row);
        await tester.pumpAndSettle();
        expect(actions.calls.last, 'menu:$value');
        expect(find.byType(NgMorePanel), findsNothing);
      }
    });

    test('refreshProgress reads the copies again: Resume follows what playback saved', () async {
      final f = movieSingle();
      final source = FakeDetailSource(fulls: {f.item.id: f.item.copyWith(viewOffsetMs: 0, durationMs: 7800000)});
      final c = NgDetailController(item: f.item, source: source);
      addTearDown(c.dispose);
      await c.load();
      expect(c.options.first.progress, isNull);
      source.fulls[f.item.id] = f.item.copyWith(viewOffsetMs: 91000, durationMs: 7800000);
      await c.refreshProgress();
      expect(c.options.first.progress, closeTo(91000 / 7800000, 0.0001));
      expect(c.item.viewOffsetMs, 91000);
    });

    testWidgets('Version & Quality on a multi-copy title offers each copy; one copy offers none', (tester) async {
      final actions = FakeDetailActions();
      await _pumpMovie(tester, movieVersions(), actions: actions);
      final picks = actions.lastMore!.versionPicks;
      expect(picks.length, 3);
      expect(picks.map((p) => p.label), everyElement(isNotEmpty));
      expect(picks.where((p) => p.selected).length, 1);
      // The picker lists them, focus starts on the one Play uses, OK answers with that option.
      NgVersionOption? answer;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async => answer = await showNgVersionPicker(context, picks: picks),
              child: const Text('open-picker'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open-picker'));
      await tester.pumpAndSettle();
      expect(find.text('Version & Quality'), findsOneWidget);
      expect(find.byKey(const ValueKey('ng-version-pick-1')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('ng-version-pick-1')));
      await tester.pumpAndSettle();
      expect(answer?.key, picks[1].option.key);

      final single = FakeDetailActions();
      await _pumpMovie(tester, movieSingle(), actions: single);
      expect(single.lastMore!.versionPicks, isEmpty);
    });

    testWidgets('Right from the last pill stays put; Down from any pill lands on the first cast tile', (tester) async {
      for (final fixture in [movieSingle(), movieVersions()]) {
        await _pumpMovie(tester, fixture);
        expect(find.byKey(const ValueKey('ng-person-0')), findsOneWidget, reason: 'the fixture has cast');
        String? castKey() {
          String? found;
          FocusManager.instance.primaryFocus?.context?.visitAncestorElements((e) {
            final k = e.widget.key;
            if (k is ValueKey<String> && k.value.startsWith('ng-person-')) found = k.value;
            return found == null;
          });
          return found;
        }

        Rect focusRect() => FocusManager.instance.primaryFocus!.rect;
        Focus.of(tester.element(find.text('More'))).requestFocus();
        await tester.pump(const Duration(milliseconds: 100));
        final at = focusRect();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump(const Duration(milliseconds: 100));
        expect(focusRect(), at, reason: 'Right from More does nothing');
        // Down from More, and from every pill walking Left, is the first cast tile.
        for (var i = 0; i < 6; i++) {
          final here = focusRect();
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
          await tester.pump(const Duration(milliseconds: 150));
          final lower = focusRect();
          if (castKey() != null) {
            expect(castKey(), 'ng-person-0', reason: 'Down from the row lands on the first cast tile');
            await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
            await tester.pump(const Duration(milliseconds: 150));
          }
          expect(lower, isNot(here));
          // Back on the pills row: walk one control Left.
          Focus.of(tester.element(find.text('More'))).requestFocus();
          await tester.pump(const Duration(milliseconds: 100));
          for (var k = 0; k < i; k++) {
            await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
            await tester.pump(const Duration(milliseconds: 100));
          }
        }
      }
    });

    testWidgets('Back closes the More panel from every row and focus returns to More', (tester) async {
      final actions = FakeDetailActions();
      await _pumpMovie(tester, movieVersions(), actions: actions);
      final values = [for (final c in actions.menuChoices) c.value];
      bool onKey(String key) {
        var found = false;
        FocusManager.instance.primaryFocus?.context?.visitAncestorElements((e) {
          if (e.widget.key == ValueKey(key)) found = true;
          return !found;
        });
        return found;
      }

      bool onMore() {
        final focus = FocusManager.instance.primaryFocus;
        final more = find.text('More');
        return focus != null && more.evaluate().length == 1 && focus.rect.contains(tester.getCenter(more));
      }

      // Focus on More (its pill's own node), then OK on the remote opens the panel.
      Future<void> openMore() async {
        if (!onMore()) {
          Focus.of(tester.element(find.text('More'))).requestFocus();
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(onMore(), isTrue, reason: 'focus reaches More');
        await tester.sendKeyEvent(LogicalKeyboardKey.select);
        await tester.pumpAndSettle();
        expect(find.byType(NgMorePanel), findsOneWidget);
      }

      await openMore();
      for (final value in values) {
        final row = find.byKey(ValueKey('ng-more-$value'));
        if (row.evaluate().isNotEmpty) {
          Focus.of(tester.element(find.descendant(of: row, matching: find.byType(Text)).first)).requestFocus();
          await tester.pump(const Duration(milliseconds: 100));
          expect(onKey('ng-more-$value'), isTrue, reason: 'focus reaches $value');
        }
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.byType(NgMorePanel), findsNothing, reason: 'Back from $value');
        expect(actions.calls, isNot(contains('menu:$value')), reason: 'Back picked $value');
        expect(onMore(), isTrue, reason: 'focus back on More after $value');
        await openMore();
      }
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

    testWidgets('wheel over related movies reveals dates, then mouse arrows reach the last movie and back', (
      tester,
    ) async {
      await _pumpMovie(tester, movieVersions());
      final related = find.byKey(const ValueKey('related'));
      final focus = FocusManager.instance.primaryFocus;
      final onPoster = tester.getTopLeft(related) + const Offset(260, 50);
      expect(onPoster.dy, lessThan(boardCanvas.height * 2));
      await tester.sendEventToBinding(PointerScrollEvent(position: onPoster, scrollDelta: const Offset(0, 600)));
      await tester.pumpAndSettle();
      Finder year(int y) => find.descendant(of: related, matching: find.textContaining('$y'));
      expect(tester.getRect(year(2000)).bottom, lessThan(boardCanvas.height * 2));
      expect(FocusManager.instance.primaryFocus, focus);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: tester.getCenter(related));
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: related, matching: find.byIcon(Symbols.chevron_right_rounded)));
      await tester.pumpAndSettle();
      expect(tester.getRect(year(2009)).right, lessThan(boardCanvas.width * 2));
      await tester.tap(find.descendant(of: related, matching: find.byIcon(Symbols.chevron_left_rounded)));
      await tester.pumpAndSettle();
      expect(tester.getRect(year(2000)).left, greaterThan(0));
    });

    testWidgets('equal-quality copies in identically named libraries identify their own servers', (tester) async {
      final main = movieVersions().item.copyWith(libraryTitle: 'Movies', serverName: 'Living Room');
      final other = main.copyWith(serverId: 's2', serverName: 'Attic', viewOffsetMs: 0);
      final actions = FakeDetailActions();
      await _pumpMovie(tester, (item: main, source: FakeDetailSource(copyList: [other])), actions: actions);
      final picks = actions.lastMore!.versionPicks;
      expect(picks, hasLength(2));
      for (final pick in picks) {
        final name = pick.option.copy.serverName!;
        expect(pick.caption, startsWith('$name · Movies'));
        final tile = find.byKey(ValueKey('ng-tile-${pick.option.key}'));
        expect(find.descendant(of: tile, matching: find.textContaining(name)), findsOneWidget);
      }
      await tester.tap(find.text('Compare versions'));
      await tester.pumpAndSettle();
      final compare = find.byType(NgCompareSheet);
      for (final name in ['Server', 'Living Room', 'Attic']) {
        expect(find.descendant(of: compare, matching: find.text(name)), findsOneWidget);
      }
      final attic = picks.singleWhere((pick) => pick.option.copy.serverName == 'Attic');
      await tester.tap(find.byKey(ValueKey('ng-compare-${attic.option.key}')));
      await tester.pumpAndSettle();
      expect(actions.calls.last, 'play ${attic.option.key}');
    });

    testWidgets('one tile per copy, best first, 3D last; focus starts on the copy in progress', (tester) async {
      await _pumpMovie(tester, movieVersions());
      final tiles = ['Resume 4K', 'Play 1080p', 'Play 3D'];
      final xs = [for (final t in tiles) tester.getTopLeft(find.text(t)).dx];
      expect(xs, orderedEquals([...xs]..sort()));
      final focused = FocusManager.instance.primaryFocus;
      expect(focused?.debugLabel, contains('av-4k'));
    });

    testWidgets('Last played has no stray separator when the copy has no resolution on the server', (tester) async {
      await _pumpMovie(tester, movieUnknownResolution());
      final line = find.textContaining(t.ng.s3c.detail.lastPlayed);
      expect(line, findsOneWidget);
      // "Last played:" then the time left, with no dot hanging between them.
      final row = find.ancestor(of: line, matching: find.byType(Row)).first;
      expect(find.descendant(of: row, matching: find.byType(NgDot)), findsNothing);
      expect(find.descendant(of: row, matching: find.textContaining('left')), findsOneWidget);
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

    testWidgets('Watchlist and Start over live under More, not as pills', (tester) async {
      await _pumpMovie(tester, movieSingle());
      expect(find.text('Watchlist'), findsNothing);
      expect(find.text('Start over'), findsNothing);
      expect(find.text('More'), findsOneWidget);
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
      expect(find.textContaining('Needs 3D TV'), findsNWidgets(2));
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

    testWidgets('movie details use separate online and offline pages', (tester) async {
      final movie = movieSingle().item;
      expect(buildNgDetailRoute(DetailRouteRequest(metadata: movie))?.settings.name, 'ng-detail');
      expect(
        buildNgDetailRoute(DetailRouteRequest(metadata: movie, isOffline: true))?.settings.name,
        'ng-offline-detail',
      );
    });

    testWidgets('desktop detail frame exposes a localized, operable Back button', (tester) async {
      final semantics = tester.ensureSemantics();
      addTearDown(semantics.dispose);
      await tester.pumpWidget(TranslationProvider(child: MaterialApp(home: ngDetailFrame(const SizedBox.expand()))));

      final back = find.bySemanticsLabel(t.common.back);
      expect(back, findsOneWidget);
      final data = tester.getSemantics(back).getSemanticsData();
      expect(data.flagsCollection.isButton, isTrue);
      expect(data.hasAction(SemanticsAction.tap), isTrue);
      expect(find.byType(AppBarBackButton), findsOneWidget);
    }, skip: !PlatformDetector.isDesktopOS());
  });
}
