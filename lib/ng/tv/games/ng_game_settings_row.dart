import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../i18n/strings.g.dart';
import '../../../profiles/active_profile_provider.dart';
import '../../../screens/games/game_settings_screen.dart';
import '../../../services/file_picker_service.dart';
import '../../../services/settings_service.dart';
import '../settings/ng_settings_rows.dart';

/// Isolate the game settings and Steam adapter from Apple Store build inputs.
class NgGameSettingsRow extends StatelessWidget {
  const NgGameSettingsRow({super.key});

  Future<void> _chooseSteamFolder(String profileId) async {
    final path = await FilePickerService.instance.getDirectoryPath(dialogTitle: t.games.steamInstallFolder);
    if (path == null) return;
    await SettingsService.instance.write(SettingsService.steamInstallRootForProfile(profileId), path);
  }

  @override
  Widget build(BuildContext context) {
    final profileId = context.watch<ActiveProfileProvider?>()?.activeId;
    return NgPageRow(
      label: t.ng.s3.set.system.games,
      enabled: profileId != null,
      page: profileId == null
          ? null
          : (_) => GameSettingsScreen(
              profileId: profileId,
              onChooseFolder: () => unawaited(_chooseSteamFolder(profileId)),
            ),
    );
  }
}
