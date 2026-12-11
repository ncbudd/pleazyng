import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../i18n/strings.g.dart';
import '../../../../navigation/ui_hooks.dart';
import '../../../../widgets/settings_builder.dart';
import '../../kit/ng_rows.dart';
import '../ng_settings.dart';
import '../ng_settings_rows.dart';

/// A connected tracker account (set-22): who is connected, the service's own actions, its on/off settings,
/// the library filter and Disconnect. One page for Trakt, Simkl, AniList, MAL and MDBList; the service-specific
/// action rows (history export, Simkl reconnect, MDBList shelves) arrive already built and stay as they are.
class NgSetTrackerAccount extends StatelessWidget {
  const NgSetTrackerAccount({super.key, required this.account});

  final TvTrackerAccount account;

  @override
  Widget build(BuildContext context) {
    return NgSettingsPage(
      title: account.title,
      children: [
        NgRow(label: account.accountTitle, caption: account.accountSubtitle, onPressed: () {}),
        for (final action in account.actions)
          NgPageRow(label: action.label, caption: action.caption, chevron: action.chevron, onPressed: action.onTap),
        NgSettingsLabel(t.settings.behavior),
        for (final toggle in account.toggles)
          NgPrefSwitch(pref: toggle.pref, label: toggle.title, caption: toggle.subtitle),
        SettingsBuilder(
          prefs: account.filterPrefs,
          builder: (context) => NgPageRow(
            label: t.services.libraryFilter.title,
            caption: account.filterSubtitle(),
            chevron: true,
            onPressed: () => account.openFilter(context),
          ),
        ),
        NgRow(label: t.common.disconnect, destructive: true, onPressed: () => unawaited(account.onDisconnect())),
      ],
    );
  }
}
