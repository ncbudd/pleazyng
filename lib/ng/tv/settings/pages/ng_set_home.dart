import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../i18n/presentation_formats.dart';
import '../../../../i18n/strings.g.dart';
import '../../../../screens/settings/home_layout_settings_screen.dart';
import '../../../../services/settings_service.dart';
import '../../../../widgets/library_management_sheet.dart';
import '../../../../widgets/settings_builder.dart';
import '../ng_settings.dart';
import '../ng_settings_rows.dart';

String? _rowsCountValue(List<String>? order) {
  if (order == null || order.isEmpty) return null;
  return t.ng.s3.set.home.rowsCount(count: formatDecimal(order.length, maximumDecimals: 0));
}

/// Short summary of visible Home rows for the Settings category list.
String? ngSetHomeValue() => _rowsCountValue(SettingsService.instanceOrNull?.read(SettingsService.homeRowOrder));

/// Home and sidebar (set-09).
class NgSetHome extends StatelessWidget {
  const NgSetHome({super.key});

  @override
  Widget build(BuildContext context) {
    final h = t.ng.s3.set.home;
    return NgSettingsPage(
      title: h.title,
      children: [
        NgPrefSwitch(pref: SettingsService.showHeroSection, label: h.tonightsPick),
        SettingsBuilder(
          prefs: [SettingsService.homeRowOrder],
          builder: (_) => NgPageRow(
            label: h.rowsOnHome,
            value: _rowsCountValue(SettingsService.instance.read(SettingsService.homeRowOrder)),
            page: (_) => const HomeLayoutSettingsScreen(),
          ),
        ),
        NgPageRow(
          label: h.librariesInSidebar,
          chevron: true,
          onPressed: () => unawaited(showLibraryManagementSheet(context)),
        ),
        NgPrefSwitch(pref: SettingsService.useGlobalHubs, label: h.oneDiscoveryRow),
        NgPrefSwitch(pref: SettingsService.nextUpOnHome, label: h.keepWatchingNextEpisodes),
        NgPrefSegmented<bool>(
          pref: SettingsService.alwaysKeepSidebarOpen,
          label: h.sidebar,
          options: [(false, h.sidebarAuto), (true, h.sidebarAlwaysOpen)],
        ),
      ],
    );
  }
}
