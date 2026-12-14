import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/navigation/tv_screen_hooks.dart';
import 'package:plezy/ng/tv/kit/ng_overlays.dart';
import 'package:plezy/ng/tv/kit/ng_kit_theme.dart';
import 'package:plezy/ng/tv/settings/pages/ng_set_subtitle_style.dart';
import 'package:plezy/ng/tv/theme/ng_tokens.dart';
import 'package:plezy/services/settings_service.dart';

import '../../test_helpers/prefs.dart';
import '../kit/kit_board.dart' show loadNgFonts;
import '../s3c/s3c_board.dart';

late BuildContext _ctx;

Widget _page() => Scaffold(
  backgroundColor: NgTokens.tv.base,
  body: Builder(
    builder: (context) {
      _ctx = context;
      return const Center(child: Text('the player page'));
    },
  ),
);

void main() {
  setUpAll(() async {
    await loadNgFonts();
    LocaleSettings.setLocaleSync(AppLocale.en);
  });

  setUp(() async {
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    await SettingsService.getInstance();
  });
  tearDown(SettingsService.resetForTesting);

  testWidgets('the style dialog is a real focus scope, fits the screen, scrolls, and Back closes only it', (
    tester,
  ) async {
    await pumpCanvas(tester, _page(), canvas: boardCanvas);
    openStyleDialog(tester);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    // Focus is inside the dialog although nothing asked for it by hand.
    final focused = FocusManager.instance.primaryFocus;
    expect(focused, isNotNull);
    final panel = tester.getRect(find.byKey(const ValueKey('ng-sheet-surface')));
    final screen = tester.getRect(find.byKey(s3cBoardKey));
    expect(panel.bottom, lessThanOrEqualTo(screen.bottom));
    expect(panel.top, greaterThanOrEqualTo(0));
    expect(focused!.context, isNotNull);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('ng-sheet-surface')),
        matching: find.byWidget(focused.context!.widget),
      ),
      findsWidgets,
    );

    // The last row (Reset) is past the panel: walking Down reaches it by scrolling.
    final reset = find.byKey(const ValueKey('ng-substyle-reset'));
    for (var i = 0; i < 14; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump(const Duration(milliseconds: 250));
    }
    expect(reset, findsOneWidget);
    expect(tester.getRect(reset).bottom, lessThanOrEqualTo(panel.bottom + 1));

    // Back closes the dialog, not the page under it.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ng-sheet-surface')), findsNothing);
    expect(find.text('the player page'), findsOneWidget);
  });
}

void openStyleDialog(WidgetTester tester) {
  showNgOverlay<void>(
    _ctx,
    name: 'ng-player-subtitle-style',
    dim: NgKit.sheetDim,
    motion: NgOverlayMotion.fromRight,
    builder: (_) => NgSubtitleStylePanel(
      child: NgSubtitleStyleBody(
        request: TvSubtitleStyleRequest(title: 'Subtitle styling', onChanged: () async {}, onReset: () async {}),
      ),
    ),
  );
}
