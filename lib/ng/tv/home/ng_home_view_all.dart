import 'package:flutter/material.dart';

import '../../../media/media_hub.dart';
import '../../../providers/discover_provider.dart';
import '../../../screens/hub_detail_screen.dart';
import '../../../utils/media_navigation_helper.dart';
import '../../../widgets/media_context_menu.dart';
import '../../core/home/home_row.dart';
import '../explore/ng_hub_grid.dart';
import 'ng_cloud_rail.dart';

/// "View all" for a Home row (parity 2.21): the row ends with a tile that opens the full grid of its hub, with
/// Keith's rules (a hub offers it only when the server says it has more; Continue Watching and Next Up page their
/// whole lists). The grid is the NG hub grid for Continue Watching and Next Up (his menu with Remove); other hubs keep his paging screen.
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
    final loadItems = hub.isContinueWatchingHub
        ? discover.loadAllContinueWatching
        : hub.isNextUpHub
        ? discover.loadAllNextUp
        : null;
    // The NG grid serves the hubs that have their own loader (Continue Watching, Next Up). A hub that pages from its
    // own media server keeps his screen, which owns that paging.
    final page = NgHubGrid.canServe(hub, loadItems: loadItems)
        ? NgHubGrid(
            hub: hub,
            loadItems: loadItems,
            openMenuOnHold: true,
            onOpen: (context, item) => navigateToMediaItem(context, item),
            decorate: (context, item, card, reload) => MediaContextMenu(
              item: item,
              isInContinueWatching: hub.isContinueWatchingHub,
              onRemoveFromContinueWatching: hub.isContinueWatchingHub
                  ? () {
                      discover.refreshContinueWatching();
                      reload();
                    }
                  : null,
              onRefresh: (_) => reload(),
              child: card,
            ),
          )
        : HubDetailScreen(
            hub: hub,
            loadItems: loadItems,
            isInContinueWatching: hub.isContinueWatchingHub,
            usesContinueWatchingAction: hub.usesContinueWatchingAction,
            onRemoveFromContinueWatching: hub.isContinueWatchingHub ? discover.refreshContinueWatching : null,
          );
    Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => page));
  }
}
