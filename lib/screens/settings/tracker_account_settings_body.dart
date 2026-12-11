import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../i18n/strings.g.dart';
import '../../navigation/ui_hooks.dart';
import '../../services/settings_service.dart';
import '../../services/trackers/tracker_constants.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/focusable_list_tile.dart';
import '../../widgets/setting_tile.dart';
import '../../widgets/settings_builder.dart';
import '../../widgets/settings_page.dart';
import '../../widgets/settings_section.dart';
import 'tracker_library_filter_screen.dart';

class TrackerSettingsToggle {
  final Pref<bool> pref;
  final IconData icon;
  final String title;
  final String subtitle;

  const TrackerSettingsToggle({required this.pref, required this.icon, required this.title, required this.subtitle});
}

/// A service-specific row under the account tile.
class TrackerAccountAction {
  final IconData icon;
  final String title;
  final String subtitle;
  final bool chevron;
  final VoidCallback onTap;

  const TrackerAccountAction({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.chevron = false,
    required this.onTap,
  });
}

class TrackerAccountSettingsBody extends StatelessWidget {
  final Widget title;

  /// [title] as text, for a front end that draws its own page header.
  final String titleText;
  final String accountTitle;
  final String? accountSubtitle;

  /// Service-specific rows shown under the account tile, in the same group.
  final List<TrackerAccountAction> accountActions;
  final TrackerService service;
  final List<TrackerSettingsToggle> toggles;
  final FutureOr<void> Function() onDisconnect;

  const TrackerAccountSettingsBody({
    super.key,
    required this.title,
    required this.titleText,
    required this.accountTitle,
    this.accountSubtitle,
    this.accountActions = const [],
    required this.service,
    required this.toggles,
    required this.onDisconnect,
  });

  @override
  Widget build(BuildContext context) {
    final custom = UiHooks.tvScreens?.trackerAccount?.call(
      context,
      TvTrackerAccount(
        title: titleText,
        accountTitle: accountTitle,
        accountSubtitle: accountSubtitle,
        actions: [
          for (final a in accountActions)
            TvTrackerAction(label: a.title, caption: a.subtitle, chevron: a.chevron, onTap: a.onTap),
        ],
        toggles: [
          for (final toggle in toggles)
            TvTrackerToggle(pref: toggle.pref, title: toggle.title, subtitle: toggle.subtitle),
        ],
        filterPrefs: [SettingsService.trackerFilterModePref(service), SettingsService.trackerFilterIdsPref(service)],
        filterSubtitle: () => TrackerLibraryFilterScreen.subtitleFor(SettingsService.instance, service),
        openFilter: (context) => unawaited(
          Navigator.of(
            context,
          ).push(MaterialPageRoute<void>(builder: (_) => TrackerLibraryFilterScreen(service: service))),
        ),
        onDisconnect: () => Future<void>.sync(onDisconnect),
      ),
    );
    if (custom != null) return custom;
    return SettingsPage(
      title: title,
      children: [
        SettingsGroup(
          children: [
            ListTile(
              leading: const AppIcon(Symbols.account_circle_rounded, fill: 1),
              title: Text(accountTitle),
              subtitle: accountSubtitle != null ? Text(accountSubtitle!) : null,
            ),
            for (final a in accountActions)
              FocusableListTile(
                leading: AppIcon(a.icon, fill: 1),
                title: Text(a.title),
                subtitle: Text(a.subtitle),
                trailing: a.chevron
                    ? AppIcon(
                        Directionality.of(context) == TextDirection.rtl
                            ? Symbols.chevron_left_rounded
                            : Symbols.chevron_right_rounded,
                        fill: 1,
                      )
                    : null,
                onTap: a.onTap,
              ),
          ],
        ),
        SettingsGroup(
          title: t.settings.behavior,
          children: [
            for (final toggle in toggles)
              SettingSwitchTile(pref: toggle.pref, icon: toggle.icon, title: toggle.title, subtitle: toggle.subtitle),
            SettingsBuilder(
              prefs: [SettingsService.trackerFilterModePref(service), SettingsService.trackerFilterIdsPref(service)],
              builder: (context) {
                final settings = SettingsService.instance;
                return FocusableListTile(
                  leading: const AppIcon(Symbols.filter_list_rounded, fill: 1),
                  title: Text(t.services.libraryFilter.title),
                  subtitle: Text(TrackerLibraryFilterScreen.subtitleFor(settings, service)),
                  trailing: const AppIcon(Symbols.chevron_right_rounded, fill: 1),
                  onTap: () => Navigator.of(
                    context,
                  ).push(MaterialPageRoute<void>(builder: (_) => TrackerLibraryFilterScreen(service: service))),
                );
              },
            ),
          ],
        ),
        const SizedBox(height: 24),
        SettingsGroup(
          children: [
            FocusableListTile(
              leading: AppIcon(Symbols.link_off_rounded, fill: 1, color: Theme.of(context).colorScheme.error),
              title: Text(t.common.disconnect, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              onTap: () => unawaited(Future<void>.sync(onDisconnect)),
            ),
          ],
        ),
        const SizedBox(height: 24),
      ],
    );
  }
}
