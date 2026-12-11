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

Future<FakeDetailActions> _pumpSeason(WidgetTester tester, {Size canvas = boardCanvas, bool golden = false}) async {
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
    NgSeasonPage(controller: controller, actions: actions),
    canvas: canvas,
    golden: golden,
  );
  await tester.pump();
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

    testWidgets('focus starts on the next episode and Down moves to the one after', (tester) async {
      await _pumpSeason(tester);
      final first = FocusManager.instance.primaryFocus?.debugLabel;
      expect(first, contains('ng-season-row'));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump(const Duration(milliseconds: 200));
      expect(FocusManager.instance.primaryFocus?.debugLabel, isNot(first));
    });
  });
}
