import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../../../i18n/strings.g.dart';
import '../../../../models/external_player_models.dart';
import '../../../../services/settings_service.dart';
import '../../../../widgets/settings_builder.dart';
import '../../kit/ng_dialogs.dart';
import '../../kit/ng_rows.dart';
import '../ng_settings.dart';
import '../ng_settings_rows.dart';

/// Other players: the switch, the detected players (one is chosen), the custom players (choose, delete) and Add
/// custom player, which asks for the name, the kind and the value one after another. Every option of his page.
class NgSetExternalPlayer extends StatelessWidget {
  const NgSetExternalPlayer({super.key});

  @override
  Widget build(BuildContext context) {
    final s = t.externalPlayer;
    return SettingsBuilder(
      prefs: [
        SettingsService.useExternalPlayer,
        SettingsService.selectedExternalPlayer,
        SettingsService.customExternalPlayers,
      ],
      builder: (context) {
        final svc = SettingsService.instance;
        final on = svc.read(SettingsService.useExternalPlayer);
        final selected = svc.read(SettingsService.selectedExternalPlayer);
        final custom = svc.read(SettingsService.customExternalPlayers);
        return NgSettingsPage(
          title: s.title,
          children: [
            NgPrefSwitch(pref: SettingsService.useExternalPlayer, label: s.useExternalPlayer),
            if (on)
              FutureBuilder<List<ExternalPlayer>>(
                future: KnownPlayers.getForCurrentPlatform(),
                builder: (context, snapshot) {
                  final detected = snapshot.data;
                  if (detected == null) return const SizedBox.shrink();
                  final players = _withSelected(detected, selected.id);
                  // Apple TV has no System Default, so with no known player installed only the custom group remains.
                  if (players.isEmpty) return const SizedBox.shrink();
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      NgSettingsLabel(s.selectPlayer),
                      for (final p in players) _PlayerRow(player: p, selectedId: selected.id),
                    ],
                  );
                },
              ),
            if (on) ...[
              NgSettingsLabel(s.customPlayers),
              for (final p in custom) ...[
                _PlayerRow(player: p, selectedId: selected.id),
                NgRow(
                  label: t.common.delete,
                  caption: p.name,
                  small: true,
                  destructive: true,
                  onPressed: () => unawaited(svc.removeCustomExternalPlayer(p.id)),
                ),
              ],
              NgRow(
                label: s.addCustomPlayer,
                small: true,
                end: NgRowEnd.chevron(),
                onPressed: () => unawaited(_addCustomPlayer(context)),
              ),
            ],
          ],
        );
      },
    );
  }
}

/// Keeps the current choice on screen when detection missed it, so a false negative cannot leave the list with
/// nothing selected.
List<ExternalPlayer> _withSelected(List<ExternalPlayer> detected, String selectedId) {
  if (detected.any((p) => p.id == selectedId)) return detected;
  final selected = KnownPlayers.findById(selectedId);
  if (selected == null || !selected.isAvailable) return detected;
  return [...detected, selected];
}

class _PlayerRow extends StatelessWidget {
  const _PlayerRow({required this.player, required this.selectedId});

  final ExternalPlayer player;
  final String selectedId;

  @override
  Widget build(BuildContext context) {
    final asset = player.iconAsset;
    Widget? icon;
    if (asset != null) {
      icon = ClipRRect(
        borderRadius: const BorderRadius.all(Radius.circular(6)),
        child: asset.endsWith('.svg')
            ? SvgPicture.asset(asset, width: 28, height: 28)
            : Image.asset(asset, width: 28, height: 28, errorBuilder: (_, _, _) => const SizedBox(width: 28)),
      );
    }
    final system = player.id == 'system_default';
    final chosen = selectedId == player.id;
    return NgRow(
      label: system ? t.externalPlayer.systemDefault : player.name,
      caption: system
          ? t.externalPlayer.systemDefaultDescription
          : t.externalPlayer.playerOptionDescription(player: player.name),
      leading: icon,
      current: chosen,
      currentFill: false,
      end: chosen ? NgRowEnd.check() : null,
      onPressed: () => unawaited(SettingsService.instance.selectExternalPlayer(player)),
    );
  }
}

/// Name, then kind (not on iOS: URL scheme only), then the value; saved only when both texts are filled in.
Future<void> _addCustomPlayer(BuildContext context) async {
  final s = t.externalPlayer;
  final name = await showNgInputDialog(context, title: s.addCustomPlayer, placeholder: s.playerNameHint);
  if (name == null || !context.mounted) return;
  var type = CustomPlayerType.urlScheme;
  if (!Platform.isIOS) {
    final command = Platform.isAndroid ? s.playerPackage : s.playerCommand;
    final picked = await showNgChoiceDialog<CustomPlayerType>(
      context,
      title: s.addCustomPlayer,
      options: [(CustomPlayerType.command, command), (CustomPlayerType.urlScheme, s.playerUrlScheme)],
      current: CustomPlayerType.command,
    );
    if (picked == null || !context.mounted) return;
    type = picked;
  }
  final (label, hint) = switch (type) {
    CustomPlayerType.urlScheme => (s.playerUrlScheme, 'myplayer://play?url='),
    CustomPlayerType.command when Platform.isAndroid => (s.playerPackage, 'com.example.player'),
    CustomPlayerType.command => (s.playerCommand, Platform.isMacOS ? 'mpv' : '/usr/bin/player'),
  };
  final value = await showNgInputDialog(context, title: label, placeholder: hint);
  if (value == null || !context.mounted) return;
  final n = name.trim();
  final v = value.trim();
  if (!SettingsService.validCustomPlayerFields(n, v)) return;
  final id = 'custom_${DateTime.now().millisecondsSinceEpoch}';
  final player = ExternalPlayer.custom(id: id, name: n, value: v, type: type);
  final svc = SettingsService.instance;
  await svc.replaceCustomExternalPlayers([...svc.read(SettingsService.customExternalPlayers), player]);
}
