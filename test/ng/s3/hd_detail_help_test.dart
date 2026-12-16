import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/models/video_backend.dart';
import 'package:plezy/ng/tv/settings/ng_hd_detail_help.dart';
import 'package:plezy/ng/tv/settings/ng_settings_rows.dart';
import 'package:plezy/services/settings_service.dart';

import '../../test_helpers/prefs.dart';
import '../harness/ng_tv_harness.dart';
import '../kit/kit_board.dart';

void main() {
  setUpAll(loadNgFonts);
  setUp(() async {
    resetSharedPreferencesForTest();
    await SettingsService.getInstance();
  });

  const pref = SettingsService.webOsHdDetail;
  test('HD detail is opt-in and respects an existing choice', () async {
    final settings = SettingsService.instance;
    expect(settings.read(pref), isFalse);
    await settings.write(pref, true);
    SettingsService.resetForTesting();
    expect((await SettingsService.getInstance()).read(pref), isTrue);
  });

  for (final (host, exo) in [
    (VideoHost.webos, false),
    (VideoHost.tizen, false),
    (VideoHost.apple, false),
    (VideoHost.android, true),
  ]) {
    testWidgets('HD detail help for ${host.name} closes without changing playback', (tester) async {
      final p = t.ng.s3.set.playbackVideo;
      await pumpNgTv(
        tester,
        Center(
          child: SizedBox(
            width: 430,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                NgPrefSwitch(pref: pref, label: p.hdDetail, caption: exo ? p.hdUpscaleHint : p.hdHint),
                NgHdDetailHelp(host: host, exo: exo),
              ],
            ),
          ),
        ),
      );
      await tester.tap(find.text(p.hdHelp));
      await tester.pumpAndSettle();
      expect(
        find.text(switch (host) {
          VideoHost.webos => p.hdLg,
          VideoHost.tizen => p.hdSamsung,
          VideoHost.apple => p.hdMpv,
          _ => p.hdExo,
        }),
        findsOneWidget,
      );
      expect(find.text(p.hdTip), findsOneWidget);
      expect(find.text(p.hdTry), exo ? findsNothing : findsOneWidget);
      expect(tester.takeException(), isNull);
      await pressKey(tester, exo ? LogicalKeyboardKey.escape : LogicalKeyboardKey.select);
      expect(find.text(p.hdTip), findsNothing);
      expect(SettingsService.instance.read(pref), isFalse);
    });
  }
}
