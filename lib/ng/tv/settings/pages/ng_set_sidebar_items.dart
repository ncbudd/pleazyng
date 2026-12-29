import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../i18n/presentation_formats.dart';
import '../../../../i18n/strings.g.dart';
import '../../../../services/settings_service.dart';
import '../../../core/prefs/ng_prefs.dart';
import '../../kit/ng_rows.dart';
import '../../shell/ng_rail_entries.dart';
import '../ng_settings.dart';
import '../ng_settings_rows.dart';

/// The sidebar entries besides the libraries that this profile could hide, or null where there is no sidebar to
/// set up (no shell above, no profile, nothing to hide).
NgRailChoices? ngSidebarChoices(BuildContext context) {
  final choices = context.watch<NgRailChoices?>();
  if (choices == null || choices.profileId == null || choices.entries.isEmpty) return null;
  return SettingsService.instanceOrNull == null ? null : choices;
}

/// Home and sidebar: the row that opens [NgSetSidebarItems], with how many entries are hidden.
class NgSidebarItemsRow extends StatelessWidget {
  const NgSidebarItemsRow({super.key, required this.choices});

  final NgRailChoices choices;

  @override
  Widget build(BuildContext context) {
    final h = t.ng.s3.set.home;
    return ValueListenableBuilder<List<String>>(
      valueListenable: SettingsService.instance.listenable(NgPrefs.railHiddenForProfile(choices.profileId!)),
      builder: (context, hidden, _) {
        // A hidden entry that is no longer offered (a source that was removed) does not count.
        final count = choices.entries.where((entry) => hidden.contains(entry.id)).length;
        return NgPageRow(
          label: h.sidebarItems,
          value: count == 0 ? null : h.sidebarItemsHidden(count: formatDecimal(count, maximumDecimals: 0)),
          page: (_) => const NgSetSidebarItems(),
        );
      },
    );
  }
}

/// Home and sidebar › Other sidebar items: a switch per place the sidebar offers besides the libraries (those are
/// hidden and ordered in Manage Libraries). Off takes the entry out of this profile's sidebar; its page stays, and
/// Home, Settings and the profile are never offered.
class NgSetSidebarItems extends StatelessWidget {
  const NgSetSidebarItems({super.key});

  @override
  Widget build(BuildContext context) {
    final title = t.ng.s3.set.home.sidebarItems;
    final choices = ngSidebarChoices(context);
    if (choices == null) return NgSettingsPage(title: title, children: const []);
    final pref = NgPrefs.railHiddenForProfile(choices.profileId!);
    // The Music page and the Music shelf of Files and books carry one name in the sidebar: say which the shelf is.
    final names = <String, int>{};
    for (final entry in choices.entries) {
      names.update(entry.label, (count) => count + 1, ifAbsent: () => 1);
    }
    String? caption(NgRailEntry entry) =>
        names[entry.label]! > 1 && entry.action == NgRailAction.library ? t.fileSources.title : null;
    return ValueListenableBuilder<List<String>>(
      valueListenable: SettingsService.instance.listenable(pref),
      builder: (context, hidden, _) => NgSettingsPage(
        title: title,
        children: [
          for (final entry in choices.entries)
            NgSwitchRow(
              key: ValueKey('sidebar-item:${entry.id}'),
              label: entry.label,
              caption: caption(entry),
              value: !hidden.contains(entry.id),
              onChanged: (shown) => unawaited(
                ngWritePref(context, pref, [
                  for (final id in hidden)
                    if (id != entry.id) id,
                  if (!shown) entry.id,
                ]),
              ),
            ),
        ],
      ),
    );
  }
}
