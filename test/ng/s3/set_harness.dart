import 'dart:io';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/navigation/ui_hooks.dart';
import 'package:plezy/ng/tv/focus/ng_back_ladder.dart';
import 'package:plezy/ng/tv/settings/ng_settings.dart';
import 'package:plezy/ng/tv/theme/ng_tokens.dart';
import 'package:plezy/providers/libraries_provider.dart';
import 'package:plezy/providers/seerr_account_provider.dart';
import 'package:plezy/providers/theme_provider.dart';
import 'package:plezy/providers/trackers_provider.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/services/supporter/supporter_mode.dart';
import 'package:plezy/services/supporter/supporter_service.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:plezy/widgets/setting_tile.dart';
import 'package:plezy/widgets/settings_section.dart';
import 'package:provider/provider.dart';

import '../../test_helpers/io_fakes.dart';

/// Parts as Keith's settings screen hands them over, for the categories made of parts.
Map<TvSettingsPart, WidgetBuilder> settingsParts() => {
  TvSettingsPart.household: (_) => SettingNavigationTile(
    icon: Symbols.home_rounded,
    title: t.householdSetup.title,
    subtitle: t.profiles.summarySingle,
    onTap: () {},
  ),
  TvSettingsPart.addConnection: (_) => SettingNavigationTile(
    icon: Symbols.add_link_rounded,
    title: t.connections.addConnection,
    subtitle: t.connections.addConnectionSubtitleNoProfile,
    onTap: () {},
  ),
  TvSettingsPart.downloads: (_) => SettingsGroup(
    title: t.settings.downloads,
    children: [
      SettingSwitchTile(
        pref: SettingsService.downloadOnWifiOnly,
        icon: Symbols.wifi_rounded,
        title: t.settings.downloadOnWifiOnly,
        subtitle: t.settings.downloadOnWifiOnlyDescription,
      ),
      SettingSwitchTile(
        pref: SettingsService.autoRemoveWatchedDownloads,
        icon: Symbols.delete_sweep_rounded,
        title: t.settings.autoRemoveWatchedDownloads,
        subtitle: t.settings.autoRemoveWatchedDownloadsDescription,
      ),
    ],
  ),
  TvSettingsPart.newEpisodes: (_) => SettingSwitchTile(
    pref: SettingsService.downloadOnWifiOnly,
    icon: Symbols.notifications_active_rounded,
    title: t.settings.newEpisodeNotifications,
    subtitle: t.settings.newEpisodeNotificationsDescription,
  ),
};

/// The settings page as the TV shell shows it: right of the rail (x 96) on the page colour.
Widget settingsPage(
  NgSettingsCategory category, {
  NgBackLadder? ladder,
  VoidCallback? onSearch,
  SupporterService? supporter,
  SeerrAccountProvider? seerr,
}) {
  final service = supporter ?? SupporterService.forTesting(availability: SupporterAvailability.hidden);
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<SupporterService>.value(value: service),
      ChangeNotifierProvider<LibrariesProvider>(create: (_) => LibrariesProvider()),
      ChangeNotifierProvider<TrackersProvider>(
        create: (_) => TrackersProvider(httpClientFactory: () => FakeHttpClient(HttpStatus.ok, const <int>[])),
      ),
      ChangeNotifierProvider<SeerrAccountProvider>.value(value: seerr ?? SeerrAccountProvider()),
      ChangeNotifierProvider<ThemeProvider>(create: (_) => ThemeProvider(supporter: service)),
    ],
    child: Builder(
      builder: (context) => Theme(
        data: monoTheme(MonoPalette.warm),
        // The shell's page colour under the settings page.
        child: ColoredBox(
          color: NgTokens.tv.base,
          child: Padding(
            padding: const EdgeInsets.only(left: 96),
            child: _withLadder(
              ladder,
              NgSettings(
                request: TvSettingsRootRequest(parts: settingsParts(), attachFocus: (_) {}, onSearch: onSearch),
                initialCategory: category,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

Widget _withLadder(NgBackLadder? ladder, Widget child) =>
    ladder == null ? child : NgBackLadderScope(ladder: ladder, child: child);
