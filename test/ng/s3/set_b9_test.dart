import 'package:flutter/material.dart' hide ThemeMode;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/navigation/ui_hooks.dart';
import 'package:plezy/ng/tv/onboarding/ng_onb_page.dart';
import 'package:plezy/ng/tv/settings/ng_settings.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/services/supporter/supporter_mode.dart';
import 'package:plezy/services/supporter/supporter_service.dart';
import 'package:plezy/utils/platform_detector.dart';

import '../../test_helpers/prefs.dart';
import '../harness/ng_tv_harness.dart';
import '../kit/kit_board.dart';
import 'set_harness.dart';

/// Goldens (1200 canvas) and focus checks for the bespoke settings sub-pages built in round B9.

String? _focusedLabel() {
  final context = FocusManager.instance.primaryFocus?.context;
  if (context == null) return null;
  String? found;
  void visit(Element e) {
    if (found != null) return;
    final w = e.widget;
    if (w is Text && w.data != null) {
      found = w.data;
      return;
    }
    e.visitChildElements(visit);
  }

  (context as Element).visitChildElements(visit);
  return found;
}

/// Opens [category], enters the pane and taps [row] (the sub-page's row), then returns the state.
Future<void> _openPage(
  WidgetTester tester,
  NgSettingsCategory category,
  String row, {
  bool board = true,
  SupporterService? supporter,
}) async {
  await tester.pumpWidget(const SizedBox.shrink());
  if (board) {
    await pumpBoard(tester, settingsPage(category, supporter: supporter), canvas: ngWideCanvas);
    final context = tester.element(find.byKey(ngBoardKey));
    await tester.runAsync(() => precacheImage(const AssetImage('assets/pleazyng.webp'), context));
  } else {
    await pumpNgTv(tester, settingsPage(category, supporter: supporter));
  }
  final state = tester.state<NgSettingsState>(find.byType(NgSettings));
  state.focusList();
  await tester.pumpAndSettle();
  state.enterPane(category);
  await tester.pumpAndSettle();
  await tester.tap(find.text(row));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadNgFonts);

  setUp(() async {
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    TvDetectionService.debugSetAppleTVOverride(false);
    UiHooks.tvSettings = ngTvSettings;
    await SettingsService.getInstance();
    NgClock.debugNow = () => DateTime(2026, 12, 10, 21, 2);
  });

  tearDown(() {
    NgClock.debugNow = null;
    UiHooks.tvSettings = null;
    TvDetectionService.debugSetAppleTVOverride(null);
    SettingsService.resetForTesting();
  });

  group('set-07 subtitle style', () {
    final s = t.ng.s3.set.subtitleStyle;

    testWidgets('golden', (tester) async {
      await _openPage(tester, NgSettingsCategory.audio, t.ng.s3.set.audio.subtitleStyle);
      await expectBoard('set-07-subtitle-style-1200');
    });

    testWidgets('focus walks the rows and the size slider saves', (tester) async {
      await _openPage(tester, NgSettingsCategory.audio, t.ng.s3.set.audio.subtitleStyle, board: false);
      expect(_focusedLabel(), s.size);
      await pressKey(tester, LogicalKeyboardKey.arrowDown);
      expect(_focusedLabel(), s.colour);
      await pressKey(tester, LogicalKeyboardKey.arrowUp);
      final before = SettingsService.instance.read(SettingsService.subtitleFontSize);
      await pressKey(tester, LogicalKeyboardKey.select);
      await pressKey(tester, LogicalKeyboardKey.arrowRight);
      await pressKey(tester, LogicalKeyboardKey.select);
      expect(SettingsService.instance.read(SettingsService.subtitleFontSize), greaterThan(before));
    });
  });

  group('set-11 theme', () {
    final supporter = SupporterService.forTesting(availability: SupporterAvailability.free);

    testWidgets('golden', (tester) async {
      await _openPage(tester, NgSettingsCategory.appearance, t.ng.s3.set.appearance.theme, supporter: supporter);
      await expectBoard('set-11-theme-1200');
    });

    testWidgets('focus moves across the cards and OK applies a theme', (tester) async {
      await _openPage(
        tester,
        NgSettingsCategory.appearance,
        t.ng.s3.set.appearance.theme,
        board: false,
        supporter: supporter,
      );
      await pressKey(tester, LogicalKeyboardKey.arrowRight);
      await pressKey(tester, LogicalKeyboardKey.select);
      expect(SettingsService.instance.read(SettingsService.themeMode), isNot(ThemeMode.system));
      await pressKey(tester, LogicalKeyboardKey.arrowDown);
      await pressKey(tester, LogicalKeyboardKey.arrowDown);
      expect(_focusedLabel(), isNotNull);
    });
  });
}
