import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../i18n/strings.g.dart';
import '../../../../profiles/active_profile_provider.dart';
import '../../../../services/new_episode_notification_service.dart';
import '../../../../services/settings_service.dart';
import '../../../../widgets/settings_builder.dart';
import '../../kit/ng_rows.dart';
import '../ng_settings.dart';
import '../ng_settings_rows.dart';

/// On/Off status of New episode notifications for the Settings category list.
String? ngSetNotificationsValue() {
  final settings = SettingsService.instanceOrNull;
  if (settings == null) return null;
  final profileId = settings.prefs.getString('active_app_profile_id');
  if (profileId == null || profileId.isEmpty) return null;
  final enabled = settings.read(SettingsService.notifyNewEpisodesForProfile(profileId));
  return enabled ? t.ng.s3.set.on : t.ng.s3.set.off;
}

/// Notifications (set-27).
class NgSetNotifications extends StatelessWidget {
  const NgSetNotifications({super.key});

  Future<void> _setNewEpisodes(BuildContext context, String profileId, bool value) async {
    await ngWritePref(context, SettingsService.notifyNewEpisodesForProfile(profileId), value);
    NewEpisodeNotificationService.instance.preferencesChanged();
  }

  @override
  Widget build(BuildContext context) {
    final n = t.ng.s3.set.notifications;
    final profileId = context.watch<ActiveProfileProvider?>()?.activeId;
    final pref = profileId == null ? null : SettingsService.notifyNewEpisodesForProfile(profileId);
    return SettingsBuilder(
      prefs: [?pref],
      builder: (context) => NgSettingsPage(
        title: n.title,
        children: [
          NgSwitchRow(
            label: n.newEpisodes,
            value: pref != null && SettingsService.instance.read(pref),
            enabled: pref != null,
            onChanged: profileId == null ? null : (value) => unawaited(_setNewEpisodes(context, profileId, value)),
          ),
        ],
      ),
    );
  }
}
