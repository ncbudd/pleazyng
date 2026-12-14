import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/ng/core/prefs/ng_prefs.dart';
import 'package:plezy/ng/tv/theme/ng_tokens.dart';
import 'package:plezy/services/settings_service.dart';

import '../../test_helpers/prefs.dart';

void main() {
  setUp(() async {
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    await SettingsService.getInstance();
  });

  tearDown(SettingsService.resetForTesting);

  test('defaults: logos and badges on, nothing else', () {
    expect(NgPrefs.titleLogos, isTrue);
    expect(NgPrefs.qualityBadges, isTrue);
    expect(NgPrefs.reduceTransparency, isFalse);
    expect(NgPrefs.strongFocus, isFalse);
    expect(NgPrefs.clock, NgClockFormat.system);
    expect(NgPrefs.playChoice, NgPlayChoice.bestAvailable);
  });

  test('stronger focus outline thickens the ring; reduce transparency makes panels opaque', () async {
    final normal = NgTokens.tv.focus.ringWidth;
    final normalCard = NgTokens.tv.focus.cardRingWidth;
    final panel = NgTokens.tv.panelSurface;
    await SettingsService.instance.write(NgPrefs.strongFocusPref, true);
    await SettingsService.instance.write(NgPrefs.reduceTransparencyPref, true);
    expect(NgTokens.tv.focus.ringWidth, greaterThan(normal));
    // S4's card ring is 2 dp (it was 4); "Stronger focus outline" adds 2.
    expect(NgTokens.tv.focus.cardRingWidth, greaterThan(normalCard));
    expect(NgTokens.tv.focus.cardRingWidth, closeTo(3.6, 0.001));
    expect(NgTokens.tv.panelSurface.a, 1.0);
    expect(panel.a, lessThan(1.0));
  });

  test('a value written is read back', () async {
    await SettingsService.instance.write(NgPrefs.clockPref, NgClockFormat.h24);
    await SettingsService.instance.write(NgPrefs.playChoicePref, NgPlayChoice.lastChoice);
    expect(NgPrefs.clock, NgClockFormat.h24);
    expect(NgPrefs.playChoice, NgPlayChoice.lastChoice);
  });
}
