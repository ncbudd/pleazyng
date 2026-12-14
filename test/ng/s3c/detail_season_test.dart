import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/ng/core/detail/ng_detail_controller.dart';
import 'package:plezy/ng/tv/detail/ng_season_page.dart';
import 'package:plezy/ng/tv/onboarding/ng_onb_page.dart';

import '../kit/kit_board.dart' show loadNgFonts;
import 'detail_fixtures.dart';
import 's3c_board.dart';

Future<FakeDetailActions> _pumpSeason(
  WidgetTester tester, {
  Size canvas = boardCanvas,
  bool golden = false,
  bool pushed = false,
}) async {
  final fixture = showBoard();
  final actions = FakeDetailActions();
  NgClock.debugNow = () => DateTime(2026, 12, 10, 20, 56);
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
  final controller = NgDetailController(item: fixture.item, source: fixture.source);
  addTearDown(controller.dispose);
  await tester.runAsync(controller.load);
  await pumpCanvas(
    tester,
    pushed ? const SizedBox(key: Key('ng-test-base')) : NgSeasonPage(controller: controller, actions: actions),
    canvas: canvas,
    golden: golden,
  );
  if (pushed) {
    unawaited(
      Navigator.of(tester.element(find.byKey(const Key('ng-test-base')))).push(
        MaterialPageRoute<bool>(
          builder: (_) => NgSeasonPage(controller: controller, actions: actions),
        ),
      ),
    );
  }
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await settleArt(tester);
  return actions;
}

void main() {
  setUpAll(() async {
    LocaleSettings.setLocaleSync(AppLocale.en);
    await loadNgFonts();
  });

  group('season page goldens (S3 det-01)', () {
    testWidgets('season', (tester) async {
      await _pumpSeason(tester, golden: true);
      await expectCanvas('s3c-season');
    });

    testWidgets('season-1200', (tester) async {
      await _pumpSeason(tester, canvas: tvCanvas, golden: true);
      await expectCanvas('s3c-season-1200');
    });
  });

  group('season page behaviour', () {
    testWidgets('lists the season tabs and the chosen season\'s episodes; 1080p is silent', (tester) async {
      await _pumpSeason(tester);
      expect(find.text('Season 2'), findsOneWidget);
      expect(find.textContaining('Carol of the Bells'), findsWidgets);
      expect(find.textContaining('1080p'), findsNothing);
    });

    testWidgets('shuffle sends the selected season to the queue launcher', (tester) async {
      final actions = await _pumpSeason(tester);
      await tester.tap(find.text(NgSeasonStrings.shuffle));
      await tester.pump();
      expect(actions.calls.single, startsWith('shuffle '));
    });
    testWidgets('focus starts on the next episode and Down moves to the one after', (tester) async {
      await _pumpSeason(tester);
      final first = FocusManager.instance.primaryFocus?.debugLabel;
      expect(first, contains('ng-season-row'));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump(const Duration(milliseconds: 200));
      expect(FocusManager.instance.primaryFocus?.debugLabel, isNot(first));
    });

    group('Back always leaves to the show page', () {
      Future<void> expectBackLeaves(WidgetTester tester) async {
        // From below the opening row Back first steps up to it; at most a few presses must reach the show.
        for (var i = 0; i < 4 && find.byType(NgSeasonPage).evaluate().isNotEmpty; i++) {
          // As on the device: the Back key first goes through the focus tree; only an unhandled one reaches the
          // system pop (and the gesture arrives as a system pop right away).
          final handled = await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pump(const Duration(milliseconds: 400));
          if (!handled) await tester.binding.handlePopRoute();
          await tester.pump(const Duration(milliseconds: 400));
        }
        expect(find.byType(NgSeasonPage), findsNothing);
      }

      testWidgets('from the opening episode row', (tester) async {
        await _pumpSeason(tester, pushed: true);
        await expectBackLeaves(tester);
      });

      testWidgets('from a row further down (even when the opening row is no longer built)', (tester) async {
        await _pumpSeason(tester, pushed: true);
        for (var i = 0; i < 10; i++) {
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
          await tester.pump(const Duration(milliseconds: 300));
        }
        await expectBackLeaves(tester);
      });

      testWidgets('from the season tabs and from the action pills', (tester) async {
        await _pumpSeason(tester, pushed: true);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
        await tester.pump(const Duration(milliseconds: 300));
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
        await tester.pump(const Duration(milliseconds: 300));
        await expectBackLeaves(tester);
      });
    });
  });
}
