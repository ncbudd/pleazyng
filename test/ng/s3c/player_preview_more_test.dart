import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/ng/core/player/ng_player_model.dart';
import 'package:plezy/ng/tv/debug/ng_player_preview.dart';

import '../kit/kit_board.dart' show loadNgFonts;

/// NG_PREVIEW=player: the More command opens the real NG More sheet (made-up data, nothing plays).
void main() {
  setUpAll(() async {
    LocaleSettings.setLocaleSync(AppLocale.en);
    await loadNgFonts();
  });

  testWidgets('More opens the NG More sheet; its rows report instead of acting', (tester) async {
    tester.view.physicalSize = const Size(1200, 675);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: NgPlayerPreview()));
    await tester.pump();
    final commands = tester.state(find.byType(NgPlayerPreview)) as NgPlayerCommands;
    commands.openMore(tester.element(find.byType(Scaffold).first));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Playback speed'), findsOneWidget);
    expect(find.text('All player options'), findsOneWidget);
    // Unmount the preview's timer before the test ends.
    await tester.pumpWidget(const SizedBox());
  });
}
