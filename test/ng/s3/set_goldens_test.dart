import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/navigation/ui_hooks.dart';
import 'package:plezy/ng/tv/kit/ng_kit_theme.dart';
import 'package:plezy/ng/tv/onboarding/ng_profiles.dart';
import 'package:plezy/ng/tv/onboarding/ng_onb_page.dart';
import 'package:plezy/ng/tv/settings/ng_settings.dart';
import 'package:plezy/ng/tv/settings/ng_settings_about.dart';
import 'package:plezy/ng/tv/theme/ng_tokens.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/utils/platform_detector.dart';

import '../../test_helpers/prefs.dart';
import '../kit/kit_board.dart';
import 'set_harness.dart';

/// The board golden at 960 x 540, then `<name>-1200` on the app's 1200 x 675 canvas. [enter] moves focus into the
/// pane (Right from the list); otherwise the category is focused.
Future<void> _board(
  WidgetTester tester,
  String name,
  NgSettingsCategory category, {
  bool enter = false,
  VoidCallback? onSearch,
  Future<void> Function(WidgetTester tester)? then,
}) async {
  NgClock.debugNow = () => DateTime(2026, 12, 10, 21, 2);
  addTearDown(() => NgClock.debugNow = null);
  for (final canvas in [null, ngWideCanvas]) {
    await tester.pumpWidget(const SizedBox.shrink());
    await pumpBoard(tester, settingsPage(category, onSearch: onSearch), canvas: canvas ?? const Size(960, 540));
    final context = tester.element(find.byKey(ngBoardKey));
    await tester.runAsync(() => precacheImage(const AssetImage('assets/branding/pleazyng-compact.webp'), context));
    final state = tester.state<NgSettingsState>(find.byType(NgSettings));
    state.focusList();
    await tester.pumpAndSettle();
    if (enter) {
      state.enterPane(category);
      await tester.pumpAndSettle();
    }
    if (then != null) await then(tester);
    await expectBoard(canvas == null ? name : '$name-1200');
  }
}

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

  testWidgets('set-01 profiles and household', (tester) async {
    await _board(tester, 'set-01-root-profiles', NgSettingsCategory.profiles, onSearch: () {});
  });

  testWidgets('set-04 playback', (tester) async {
    await _board(tester, 'set-04-playback', NgSettingsCategory.playback, enter: true);
  });

  testWidgets('set-05 playback, video and HDR', (tester) async {
    await _board(
      tester,
      'set-05-playback-video',
      NgSettingsCategory.playback,
      enter: true,
      then: (tester) async {
        await tester.tap(find.text(t.ng.s3.set.playback.videoAndHdr));
        await tester.pumpAndSettle();
      },
    );
  });

  testWidgets('set-04 sound output sub-page', (tester) async {
    await _board(
      tester,
      'set-04-sound-output',
      NgSettingsCategory.playback,
      enter: true,
      then: (tester) async {
        await tester.tap(find.text(t.ng.s3.set.playback.soundOutput));
        await tester.pumpAndSettle();
      },
    );
  });

  testWidgets('set-06 audio and subtitles', (tester) async {
    await _board(tester, 'set-06-audio-subs', NgSettingsCategory.audio, enter: true);
  });

  testWidgets('set-10 appearance', (tester) async {
    await _board(tester, 'set-10-appearance', NgSettingsCategory.appearance, enter: true);
  });

  testWidgets('set-14 language and accessibility', (tester) async {
    await _board(tester, 'set-14-language', NgSettingsCategory.language, enter: true);
  });

  testWidgets('set-20 downloads', (tester) async {
    await _board(tester, 'set-20-downloads', NgSettingsCategory.downloads, enter: true);
  });

  testWidgets('set-25 parental controls', (tester) async {
    await _board(tester, 'set-25-parental', NgSettingsCategory.parental, enter: true);
  });

  testWidgets('set-09 home and sidebar', (tester) async {
    await _board(tester, 'set-09-home-sidebar', NgSettingsCategory.home, enter: true);
  });

  testWidgets('set-15 remote and buttons', (tester) async {
    await _board(tester, 'set-15-remote-buttons', NgSettingsCategory.remote, enter: true);
  });

  testWidgets('set-16 live TV and DVR', (tester) async {
    await _board(tester, 'set-16-live-tv', NgSettingsCategory.liveTv, enter: true);
  });

  testWidgets('set-21 services and accounts', (tester) async {
    await _board(tester, 'set-21-services', NgSettingsCategory.services, enter: true);
  });

  testWidgets('set-27 notifications', (tester) async {
    await _board(tester, 'set-27-notifications', NgSettingsCategory.notifications, enter: true);
  });

  testWidgets('set-28 system', (tester) async {
    await _board(tester, 'set-28-system', NgSettingsCategory.system, enter: true);
  });

  testWidgets('set-31 help and diagnostics', (tester) async {
    await _board(tester, 'set-31-help', NgSettingsCategory.help, enter: true);
  });

  testWidgets('set-34 about', (tester) async {
    NgSettingsAbout.debugVersion = '1.0.0';
    NgSettingsAbout.debugLicenseCount = 214;
    addTearDown(() {
      NgSettingsAbout.debugVersion = null;
      NgSettingsAbout.debugLicenseCount = null;
    });
    await _board(tester, 'set-34-about', NgSettingsCategory.about, enter: true);
  });

  testWidgets('set-35 a reading page opened from About: Parent > Page, the ring on the text block', (tester) async {
    NgSettingsAbout.debugVersion = '1.0.0';
    NgSettingsAbout.debugLicenseCount = 214;
    addTearDown(() {
      NgSettingsAbout.debugVersion = null;
      NgSettingsAbout.debugLicenseCount = null;
    });
    await _board(
      tester,
      'set-35-reading',
      NgSettingsCategory.about,
      enter: true,
      then: (tester) async {
        await tester.tap(find.text(t.ng.s3.set.about.privacy));
        await tester.pumpAndSettle();
      },
    );
  });

  testWidgets('set-26 settings locked by the profile PIN', (tester) async {
    NgClock.debugNow = () => DateTime(2026, 12, 10, 21, 2);
    addTearDown(() => NgClock.debugNow = null);
    for (final canvas in [null, ngWideCanvas]) {
      await pumpBoard(
        tester,
        ColoredBox(
          color: NgTokens.tv.base,
          child: Stack(
            children: [
              Padding(
                padding: const EdgeInsets.only(left: 96),
                child: NgSettingsLocked(request: TvSettingsLockedRequest(checking: true, onUnlock: () {})),
              ),
              const ColoredBox(color: NgKit.panelDim, child: SizedBox.expand()),
              NgPinPanel(
                profile: const NgProfileEntry(id: 's', name: 'Settings', locked: true),
                title: t.ng.s3.set.pinTitle,
                lock: true,
                debugFilled: 1,
                debugKey: '4',
                check: (_) async => const NgPinResult.ok(),
                onDone: (_) {},
              ),
            ],
          ),
        ),
        canvas: canvas ?? const Size(960, 540),
      );
      await expectBoard(canvas == null ? 'set-26-locked' : 'set-26-locked-1200');
    }
  });
}
