import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../i18n/strings.g.dart';
import '../../../../profiles/active_profile_provider.dart';
import '../../../../providers/seerr_account_provider.dart';
import '../../../../providers/trackers_provider.dart';
import '../../../../screens/settings/hardcover_settings_screen.dart';
import '../../../../screens/settings/remote_streaming_settings_screen.dart';
import '../../../../screens/settings/seerr_connect_screen.dart';
import 'ng_set_seerr.dart';
import '../../../../screens/settings/tracker_connection_availability.dart';
import '../../../../screens/settings/tracker_service_info.dart';
import '../../../../screens/sources/sources_screen.dart';
import '../../../../services/hardcover/hardcover_account_store.dart';
import '../../../../services/remote_streams/remote_streaming_provider.dart';
import '../../../../services/trackers/tracker_constants.dart';
import '../../../../sources/source_controller.dart';
import '../../../../utils/apple_store_profile.dart';
import '../../kit/ng_buttons.dart';
import '../../kit/ng_overlays.dart';
import '../ng_settings.dart';
import '../ng_settings_rows.dart';

/// Connected service state is held per profile in async providers rather than [SettingsService] prefs.
String? ngSetServicesValue() => null;

/// Services and accounts (set-21).
class NgSetServices extends StatelessWidget {
  const NgSetServices({super.key});

  Future<void> _openTracker(BuildContext context, TrackerServiceInfo info, bool connected) async {
    if (connected) {
      await ngOpenSettingsPage(context, (_) => info.buildSettingsScreen());
      return;
    }
    switch (trackerConnectionRequirement(info.service)) {
      case final requirement?:
        await showNgOverlay<void>(
          context,
          name: 'dlg-tracker-requirement',
          builder: (dialogContext) => NgCentered(
            child: NgDialogCard(
              title: info.displayName,
              body: requirement.message,
              actions: [
                NgPill(
                  label: t.common.close,
                  autofocus: true,
                  onPressed: () => Navigator.of(dialogContext).pop(),
                ),
              ],
            ),
          ),
        );
      case null:
        await info.startConnection(context);
    }
  }

  Widget _trackerRow(BuildContext context, TrackerService service, String label, TrackersProvider? trackers) {
    final s = t.ng.s3.set.services;
    final info = TrackerServiceInfo.all.firstWhere((e) => e.service == service);
    final connected = trackers != null && info.isConnected(context);
    return NgPageRow(
      label: label,
      value: trackers == null ? null : (connected ? s.connected : s.notConnected),
      chevron: true,
      onPressed: () => unawaited(_openTracker(context, info, connected)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = t.ng.s3.set.services;
    final trackers = context.watch<TrackersProvider?>();
    final seerr = context.watch<SeerrAccountProvider?>();
    final seerrConnected = seerr?.isConnected ?? false;
    final sources = context.watch<SourceController?>();
    final streaming = context.watch<RemoteStreamingProvider?>();
    final hasAddons = !appleStoreRestricted && (streaming?.addons.isNotEmpty ?? false);

    return NgSettingsPage(
      title: s.title,
      children: [
        _trackerRow(context, TrackerService.trakt, s.trakt, trackers),
        NgPageRow(
          label: s.seerr,
          value: seerr == null ? null : (seerrConnected ? s.connected : s.notConnected),
          page: (_) => seerrConnected ? const NgSetSeerr() : const SeerrConnectScreen(),
        ),
        _trackerRow(context, TrackerService.simkl, s.simkl, trackers),
        _trackerRow(context, TrackerService.anilist, s.anilist, trackers),
        _trackerRow(context, TrackerService.mal, s.mal, trackers),
        _trackerRow(context, TrackerService.mdblist, s.mdblist, trackers),
        const _HardcoverRow(),
        NgPageRow(
          label: s.filesAndPodcasts,
          value: sources == null ? null : (sources.sources.isNotEmpty ? t.ng.s3.set.on : t.ng.s3.set.off),
          page: (_) => const SourcesScreen(),
        ),
        NgPageRow(
          label: s.streamingAddons,
          value: streaming == null ? null : (hasAddons ? t.ng.s3.set.on : t.ng.s3.set.off),
          enabled: !appleStoreRestricted,
          page: appleStoreRestricted ? null : (_) => const RemoteStreamingSettingsScreen(addonsOnly: true),
        ),
      ],
    );
  }
}

class _HardcoverRow extends StatefulWidget {
  const _HardcoverRow();

  @override
  State<_HardcoverRow> createState() => _HardcoverRowState();
}

class _HardcoverRowState extends State<_HardcoverRow> {
  SourceController? _sources;
  String? _profileId;
  Future<bool?>? _future;

  Future<bool?> _loadConnected(SourceController? sources, String? profileId) async {
    if (sources == null || profileId == null) return null;
    await sources.ready;
    final session = await HardcoverAccountStore(sources.repository).load(profileId);
    return session != null;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final profileId = context.watch<ActiveProfileProvider?>()?.activeId;
    final sources = context.watch<SourceController?>();
    if (!identical(sources, _sources) || profileId != _profileId) {
      _sources = sources;
      _profileId = profileId;
      _future = _loadConnected(sources, profileId);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = t.ng.s3.set.services;
    final profileId = _profileId;
    return FutureBuilder<bool?>(
      future: _future,
      builder: (context, snapshot) {
        final connected = snapshot.data;
        return NgPageRow(
          label: s.hardcover,
          value: connected == null ? null : (connected ? s.connected : s.notConnected),
          enabled: profileId != null,
          page: profileId == null ? null : (_) => HardcoverSettingsScreen(profileId: profileId),
        );
      },
    );
  }
}
