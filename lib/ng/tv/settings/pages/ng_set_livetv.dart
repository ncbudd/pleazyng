import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../i18n/strings.g.dart';
import '../../../../iptv/iptv_models.dart';
import '../../../../iptv/iptv_source_repository.dart';
import '../../../../profiles/active_profile_provider.dart';
import '../../../../screens/iptv/iptv_channels_settings_screen.dart';
import '../../../../screens/iptv/iptv_lineup_order_screen.dart';
import '../../../../screens/iptv/iptv_sources_settings_screen.dart';
import '../../../../utils/snackbar_helper.dart';
import '../../kit/ng_dialogs.dart';
import '../ng_settings.dart';
import '../ng_settings_rows.dart';

/// Channel count is async per profile in [IptvSourceRepository], not synchronous in prefs.
String? ngSetLivetvValue() => null;

/// Live TV and DVR (set-16).
class NgSetLivetv extends StatelessWidget {
  const NgSetLivetv({super.key});

  Future<IptvSourceSummary?> _pickSource(BuildContext context, String profileId, String title) async {
    final repository = context.read<IptvSourceRepository>();
    final sources = await repository.sources(profileId);
    if (!context.mounted) return null;
    if (sources.isEmpty) {
      await ngOpenSettingsPage(context, (_) => IptvSourcesSettingsScreen(profileId: profileId));
      return null;
    }
    if (sources.length == 1) return sources.first;
    return showNgChoiceDialog<IptvSourceSummary>(
      context,
      title: title,
      options: [for (final s in sources) (s, s.displayName)],
    );
  }

  Future<void> _openChannels(BuildContext context) async {
    final profileId = context.read<ActiveProfileProvider?>()?.activeId;
    if (profileId == null) return;
    final source = await _pickSource(context, profileId, t.ng.s3.set.livetv.channels);
    if (source == null || !context.mounted) return;
    await ngOpenSettingsPage(context, (_) => IptvChannelsSettingsScreen(profileId: profileId, sourceId: source.id));
  }

  Future<void> _openChannelOrder(BuildContext context) async {
    final profileId = context.read<ActiveProfileProvider?>()?.activeId;
    if (profileId == null) return;
    final repository = context.read<IptvSourceRepository>();
    final source = await _pickSource(context, profileId, t.ng.s3.set.livetv.channelOrder);
    if (source == null || !context.mounted) return;
    final channels = await repository.editableChannels(profileId, source.id);
    if (!context.mounted) return;
    final original = [for (final c in channels) c.id];
    final order = await Navigator.of(
      context,
    ).push<List<String>>(MaterialPageRoute(builder: (_) => IptvLineupOrderScreen(channels: channels)));
    if (order == null || !context.mounted) return;
    try {
      await repository.saveLineupOrder(profileId, source.id, original, order);
    } on IptvImportException {
      if (context.mounted) showErrorSnackBar(context, t.iptv.orderChanged);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = t.ng.s3.set.livetv;
    final profileId = context.watch<ActiveProfileProvider?>()?.activeId;
    return NgSettingsPage(
      title: l.title,
      children: [
        NgPageRow(
          label: l.sources,
          page: (_) => IptvSourcesSettingsScreen(profileId: profileId),
        ),
        NgPageRow(
          label: l.channels,
          enabled: profileId != null,
          chevron: true,
          onPressed: () => unawaited(_openChannels(context)),
        ),
        NgPageRow(
          label: l.channelOrder,
          enabled: profileId != null,
          chevron: true,
          onPressed: () => unawaited(_openChannelOrder(context)),
        ),
      ],
    );
  }
}
