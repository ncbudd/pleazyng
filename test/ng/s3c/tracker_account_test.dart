import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/navigation/ui_hooks.dart';
import 'package:plezy/ng/tv/onboarding/ng_onb_routes.dart';
import 'package:plezy/ng/tv/settings/ng_settings.dart';
import 'package:plezy/screens/settings/tracker_account_settings_body.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/services/trackers/tracker_constants.dart';

import '../../test_helpers/prefs.dart';
import '../../test_helpers/theme.dart';
import '../kit/kit_board.dart' show loadNgFonts;
import 's3c_board.dart';

/// A connected tracker account (set-22): account, the service's own action, the switches, the library filter,
/// Disconnect. Fake account name only.

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadNgFonts);
  setUp(() async {
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    await SettingsService.getInstance();
    LocaleSettings.setLocaleSync(AppLocale.en);
    UiHooks.tvScreens = ngTvScreens;
    UiHooks.tvSettings = ngTvSettings;
  });
  tearDown(() {
    UiHooks.tvScreens = null;
    UiHooks.tvSettings = null;
  });

  Widget page(List<String> log) => Theme(
    data: ThemeData(brightness: Brightness.dark, extensions: const [testMonoTokens]),
    child: ColoredBox(
      color: const Color(0xFF14110F),
      child: TrackerAccountSettingsBody(
        title: const Text('Trakt'),
        titleText: 'Trakt',
        accountTitle: 'Connected as example-user',
        accountSubtitle: 'Connected',
        service: TrackerService.trakt,
        accountActions: [
          TrackerAccountAction(
            icon: Icons.download,
            title: 'Export history',
            subtitle: 'To a file',
            onTap: () => log.add('export'),
          ),
        ],
        toggles: [
          TrackerSettingsToggle(
            pref: SettingsService.scrobblePref(TrackerService.trakt),
            icon: Icons.timer,
            title: 'Scrobble',
            subtitle: 'Send what you watch',
          ),
        ],
        onDisconnect: () => log.add('disconnect'),
      ),
    ),
  );

  testWidgets('tracker account in the NG page: every row is there; the switch and Disconnect work; golden', (
    tester,
  ) async {
    final log = <String>[];
    await pumpCanvas(tester, page(log), canvas: tvCanvas, golden: true);
    expect(find.text('Connected as example-user'), findsOneWidget);
    expect(find.text('Export history'), findsOneWidget);
    expect(find.text('Scrobble'), findsOneWidget);
    expect(find.text(t.services.libraryFilter.title), findsOneWidget);
    await expectCanvas('set-22-tracker-account-1200');

    final before = SettingsService.instance.read(SettingsService.scrobblePref(TrackerService.trakt));
    await tester.tap(find.text('Scrobble'));
    await tester.pumpAndSettle();
    expect(SettingsService.instance.read(SettingsService.scrobblePref(TrackerService.trakt)), !before);

    await tester.tap(find.text('Export history'));
    await tester.tap(find.text(t.common.disconnect));
    await tester.pump();
    expect(log, ['export', 'disconnect']);
  });
}
