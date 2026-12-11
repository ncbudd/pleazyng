import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/navigation/ui_hooks.dart';
import 'package:plezy/ng/core/music/ng_sound_model.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/utils/platform_detector.dart';
import '../../test_helpers/prefs.dart';
import 'package:plezy/ng/tv/onboarding/ng_onb_page.dart';
import 'package:plezy/ng/tv/settings/ng_settings.dart';
import 'package:plezy/ng/tv/settings/pages/ng_set_music_sound.dart';

import '../harness/ng_tv_harness.dart';
import '../kit/kit_board.dart';
import '../s3/set_harness.dart';
import 'tools_test.dart' show FakeSound;

/// Music sound inside Settings > Audio and subtitles (the mus-06 board): the equaliser is a detail pane.
void main() {
  setUpAll(loadNgFonts);

  setUp(() async {
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    TvDetectionService.debugSetAppleTVOverride(false);
    UiHooks.tvSettings = ngTvSettings;
    await SettingsService.getInstance();
  });

  tearDown(() {
    UiHooks.tvSettings = null;
    TvDetectionService.debugSetAppleTVOverride(null);
    SettingsService.resetForTesting();
  });

  Future<FakeSound> open(WidgetTester tester, {required bool board}) async {
    final source = FakeSound(
      const NgSoundSnapshot(bands: [1, 2, 1, -1, -2, -1, 0, 3, 1, 0], preamp: -3, leveling: 'automatic'),
    );
    NgClock.debugNow = () => DateTime(2026, 12, 10, 21, 2);
    addTearDown(() => NgClock.debugNow = null);
    NgSetMusicSound.debugSource = (_) => source;
    addTearDown(() => NgSetMusicSound.debugSource = null);
    await tester.pumpWidget(const SizedBox.shrink());
    if (board) {
      await pumpBoard(tester, settingsPage(NgSettingsCategory.audio), canvas: ngWideCanvas);
    } else {
      await pumpNgTv(tester, settingsPage(NgSettingsCategory.audio));
    }
    final state = tester.state<NgSettingsState>(find.byType(NgSettings));
    state.focusList();
    await tester.pumpAndSettle();
    state.enterPane(NgSettingsCategory.audio);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Music sound'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Equaliser'));
    await tester.pumpAndSettle();
    return source;
  }

  testWidgets('golden', (tester) async {
    await open(tester, board: true);
    expect(find.text('Music sound'), findsWidgets);
    await expectBoard('mus-06-equaliser-settings-1200');
  });

  testWidgets('the equaliser pane lists the presets, the bands and the save rows', (tester) async {
    final source = await open(tester, board: false);
    for (final n in ['Flat', 'Warm', 'Speech', 'Bass lift', 'Mine', 'Volume before the equaliser']) {
      expect(find.text(n), findsOneWidget, reason: n);
    }
    await tester.tap(find.text('Warm'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(source.calls, contains('builtin:warm'));
    await tester.drag(find.text('Flat'), const Offset(0, -900));
    await tester.pumpAndSettle();
    expect(find.text('Save as preset...'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
  });
}
