import 'package:flutter/material.dart';

import '../../../media/media_hub.dart';
import '../../../providers/discover_provider.dart';
import '../../../screens/hub_detail_screen.dart';
import '../../core/home/home_row.dart';
import 'ng_cloud_rail.dart';

/// "View all" for a Home row (parity 2.21): the row ends with a tile that opens the full grid of its hub, with
/// Keith's rules (a hub offers it only when the server says it has more; Continue Watching and Next Up page their
/// whole lists). The grid is Keith's hub screen for now; it is the one stop of this path that is not NG yet.
class NgHomeViewAll {
  const NgHomeViewAll._();

  /// The server hub a Home row was built from: server hub rows carry `hub:<server>:<identifier or id>`, Keep
  /// watching comes from the Continue Watching hub.
  static MediaHub? hubFor(HomeRow row, List<MediaHub> hubs) {
    if (row.kind == HomeRowKind.keepWatching) {
      for (final hub in hubs) {
        if (hub.isContinueWatchingHub) return hub;
      }
      return null;
    }
    if (row.kind != HomeRowKind.serverHub) return null;
    for (final hub in hubs) {
      if (row.id == 'hub:${hub.serverId ?? ''}:${hub.identifier ?? hub.id}') return hub;
    }
    return null;
  }

  /// What the row's "View all" tile does, or null when the row has none.
  static VoidCallback? actionFor(BuildContext context, HomeRow row, DiscoverProvider? discover) {
    if (row.id == NgCloudFeed.rowId) return () => NgCloudFeed.openAll(context);
    if (discover == null) return null;
    final hub = hubFor(row, discover.hubs);
    if (hub == null || !hub.more) return null;
    return () => open(context, hub, discover);
  }

  /// Opens [hub]'s grid.
  static void open(BuildContext context, MediaHub hub, DiscoverProvider discover) {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => HubDetailScreen(
          hub: hub,
          loadItems: hub.isContinueWatchingHub
              ? discover.loadAllContinueWatching
              : hub.isNextUpHub
              ? discover.loadAllNextUp
              : null,
          isInContinueWatching: hub.isContinueWatchingHub,
          usesContinueWatchingAction: hub.usesContinueWatchingAction,
          onRemoveFromContinueWatching: hub.isContinueWatchingHub ? discover.refreshContinueWatching : null,
        ),
      ),
    );
  }
}
