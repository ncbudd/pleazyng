import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/models/home_section_config.dart';
import 'package:plezy/ng/core/home/home_hero_prefs.dart';
import 'package:plezy/services/settings_service.dart';

import '../../test_helpers/prefs.dart';

void main() {
  setUp(() {
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
  });

  test('rotation follows his hero settings', () async {
    final settings = await SettingsService.getInstance();
    expect(ngSpotlightMayAutoSlide(null), isTrue);
    expect(ngSpotlightMayAutoSlide(settings), isTrue, reason: 'no hero rows: as before');

    await settings.write(SettingsService.homeSections, [
      HomeSectionConfig(
        id: 'a',
        title: 'A',
        kind: HomeSectionKind.recentlyAdded,
        heroStyle: true,
        heroAutoSlide: false,
      ),
    ]);
    expect(
      ngSpotlightMayAutoSlide(settings, rowAutoSlide: settings.read(SettingsService.homeSections).first.heroAutoSlide),
      isFalse,
    );

    await settings.write(SettingsService.homeSections, [
      HomeSectionConfig(
        id: 'a',
        title: 'A',
        kind: HomeSectionKind.recentlyAdded,
        heroStyle: true,
        heroAutoSlide: false,
      ),
      HomeSectionConfig(id: 'b', title: 'B', kind: HomeSectionKind.recentlyAdded, heroStyle: true),
    ]);
    final rows = settings.read(SettingsService.homeSections);
    expect(ngSpotlightMayAutoSlide(settings, rowAutoSlide: rows.first.heroAutoSlide), isFalse);
    expect(ngSpotlightMayAutoSlide(settings, rowAutoSlide: rows.last.heroAutoSlide), isTrue);

    await settings.write(SettingsService.showHeroSection, false);
    expect(ngSpotlightMayAutoSlide(settings), isFalse, reason: 'Show hero section off');
  });
}
