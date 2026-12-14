import 'dart:async';

import 'package:flutter/material.dart';

import '../../../media/ids.dart';
import '../../../media/media_hub.dart';
import '../../../media/media_item.dart';
import '../../../media/media_kind.dart';
import '../../../media/media_server_client.dart';
import '../../../providers/discover_provider.dart';
import '../../../screens/hub_detail_screen.dart';
import '../../../utils/media_navigation_helper.dart';
import '../../../utils/provider_extensions.dart';
import '../../../widgets/media_context_menu.dart';
import '../../core/home/home_row.dart';
import '../../core/home/home_row_builders.dart' show isRecentlyAddedHub;
import '../detail/ng_more_panel.dart' show ngItemMenuPresenter;
import '../explore/ng_hub_grid.dart';
import 'ng_cloud_rail.dart';

/// "View all" for a Home row (parity 2.21): the row ends with a tile that opens the full grid of its hub, with
/// Keith's rules (a hub offers it only when the server says it has more; Continue Watching and Next Up page their
/// whole lists). The grid is the NG [NgHubGrid] over Keith's loaders; a hub it cannot serve opens his hub screen.
class NgHomeViewAll {
  const NgHomeViewAll._();

  /// Prefer the original server, library and hub even after reordering or loading the Home cache.
  static MediaHub? hubFor(HomeRow row, List<MediaHub> hubs) {
    if (row.sourceHubId != null) {
      return hubs
          .where(
            (hub) =>
                hub.id == row.sourceHubId && hub.serverId == row.sourceServerId && hub.libraryId == row.sourceLibraryId,
          )
          .firstOrNull;
    }
    // Older caches and unconfigured server rows only carry a display key.
    if (row.id.startsWith('hub:')) {
      MediaHub? empty;
      final counts = <String, int>{};
      for (final hub in hubs) {
        final base = 'hub:${hub.serverId ?? ''}:${hub.identifier ?? hub.id}';
        if (hub.items.isEmpty) {
          if (row.id == base) empty ??= hub;
          continue;
        }
        final instance = counts.update(base, (i) => i + 1, ifAbsent: () => 0);
        if (row.id == (instance == 0 ? base : '$base#$instance')) return hub;
      }
      return empty;
    }
    if (row.kind == HomeRowKind.keepWatching) {
      for (final hub in hubs) {
        if (hub.isContinueWatchingHub) return hub;
      }
      return null;
    }
    if (row.kind == HomeRowKind.justAddedMovies) {
      for (final hub in hubs) {
        if (!hub.isContinueWatchingHub &&
            !hub.isNextUpHub &&
            isRecentlyAddedHub(hub) &&
            hub.items.any((i) => i.kind == MediaKind.movie)) {
          return hub;
        }
      }
      return null;
    }
    if (row.kind == HomeRowKind.newEpisodes || row.kind == HomeRowKind.justAddedShows) {
      for (final hub in hubs) {
        if (!hub.isContinueWatchingHub &&
            !hub.isNextUpHub &&
            isRecentlyAddedHub(hub) &&
            hub.items.any(
              (i) => i.kind == MediaKind.episode || i.kind == MediaKind.season || i.kind == MediaKind.show,
            )) {
          return hub;
        }
      }
      return null;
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

  /// The page size of Keith's hub screen.
  static const int pageSize = 200;

  /// Keith's paging of a server hub (his `HubDetailScreen` calls): the offset-paged Jellyfin `.recent` hubs page on
  /// demand; others load a first page, then the rest (a Plex hub that cannot continue is replaced by its whole list).
  /// Null when there is no client for the hub's server.
  static NgHubPager? pagerFor(MediaHub hub, MediaServerClient? client) {
    if (client == null || (hub.serverId != null && hub.serverId != client.serverId)) return null;
    final section = hub.libraryId;
    // MediaBrowser scopes library.* requests by ParentId. It can omit
    // libraryId on returned episodes. Explicit conflicting IDs never belong.
    final scoped =
        section != null &&
        client.backend.usesMediaBrowserApi &&
        hub.id.startsWith('library.$section.') &&
        hub.id.lastIndexOf('.') == 'library.$section'.length;
    List<MediaItem> filtered(List<MediaItem> items) => [
      for (final item in items)
        if ((item.serverId == null || item.serverId == client.serverId) &&
            (section == null || item.libraryId == section || (scoped && item.libraryId == null)))
          if (scoped && item.libraryId == null) item.copyWith(libraryId: section) else item,
    ];
    final onDemand = client.backend.usesMediaBrowserApi && hub.id.endsWith('.recent');
    var consumed = 0;
    var replace = false;
    return NgHubPager(
      onDemand: onDemand,
      first: () async {
        final page = await client.fetchMoreHubItemsPage(hub.id, start: 0, size: pageSize);
        consumed = page.items.length;
        replace = !onDemand && !client.backend.usesMediaBrowserApi && consumed < page.totalCount;
        return NgHubPage(items: filtered(page.items), total: page.totalCount, hasMore: consumed < page.totalCount);
      },
      next: () async {
        if (replace) {
          final items = filtered(await client.fetchMoreHubItems(hub.id));
          if (items.isEmpty) throw StateError('Hub continuation returned no items');
          return NgHubPage(items: items, total: items.length, replace: true);
        }
        final page = await client.fetchMoreHubItemsPage(hub.id, start: consumed, size: pageSize);
        consumed += page.items.length;
        return NgHubPage(
          items: filtered(page.items),
          total: page.totalCount,
          hasMore: page.items.isNotEmpty && consumed < page.totalCount,
        );
      },
    );
  }

  /// Opens [hub]'s grid.
  static void open(BuildContext context, MediaHub hub, DiscoverProvider? discover, {VoidCallback? refresh}) {
    // A profile-wide viewing loader cannot serve a library-specific shelf.
    final loader = hub.libraryId != null
        ? null
        : hub.isContinueWatchingHub
        ? discover?.loadAllContinueWatching
        : hub.isNextUpHub
        ? discover?.loadAllNextUp
        : null;
    final serverId = hub.serverId;
    final client = serverId == null ? null : context.tryGetMediaClientForServer(ServerId(serverId));
    final pager = loader == null ? pagerFor(hub, client) : null;
    final Widget page;
    if (NgHubGrid.canServe(hub, loadItems: loader, pager: pager)) {
      final keepWatching = hub.isContinueWatchingHub;
      page = NgHubGrid(
        hub: hub,
        loadItems: loader,
        pager: pager,
        onOpen: (context, item) => navigateToMediaItem(context, item, playDirectly: hub.usesContinueWatchingAction),
        onMenu: (context, item) async {
          final focus = FocusManager.instance.primaryFocus?.context;
          focus?.findAncestorStateOfType<MediaContextMenuState>()?.showContextMenu(focus);
        },
        refetch: (source) async {
          final id = source.serverId;
          if (id == null) return null;
          return context.tryGetMediaClientForServer(ServerId(id))?.fetchItem(source.id);
        },
        decorate: (context, item, card, controls) => MediaContextMenu(
          item: item,
          presenter: ngItemMenuPresenter(item),
          isInContinueWatching: keepWatching,
          onRefresh: controls.refresh,
          onRemoveFromContinueWatching: keepWatching
              ? () {
                  unawaited(discover?.refreshContinueWatching());
                  refresh?.call();
                  controls.reload();
                }
              : null,
          child: card,
        ),
      );
    } else {
      page = HubDetailScreen(
        hub: hub,
        loadItems: loader,
        isInContinueWatching: hub.isContinueWatchingHub,
        usesContinueWatchingAction: hub.usesContinueWatchingAction,
        onRemoveFromContinueWatching: hub.isContinueWatchingHub ? (discover?.refreshContinueWatching ?? refresh) : null,
      );
    }
    Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => page));
  }
}
