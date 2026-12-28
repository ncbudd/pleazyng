import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../../../media/ids.dart';
import '../../../media/media_item.dart';
import '../../../media/media_item_merge.dart';
import '../../../media/media_kind.dart';
import '../../../media/media_rating.dart';
import '../../../media/media_server_client.dart';
import '../../../media/title_copies.dart';
import '../../../providers/catalog_sources_provider.dart';
import '../../../providers/multi_server_provider.dart';
import '../../../providers/hidden_libraries_provider.dart';
import '../../../services/data_aggregation_service.dart';
import '../../../utils/external_ids.dart';
import '../../../utils/provider_extensions.dart';
import '../library/ng_copy_watch_sync.dart';
import 'ng_detail_controller.dart';

/// [NgDetailSource] on the app's media clients, copy lookup and watchlist sources.
class AppDetailSource implements NgDetailSource {
  AppDetailSource({required this.clientFor, this.aggregation, this.catalog, this.servers, this.hidden});

  factory AppDetailSource.of(BuildContext context) => AppDetailSource(
    clientFor: (serverId) => context.tryGetMediaClientForServer(serverIdOrNull(serverId)),
    aggregation: context.read<MultiServerProvider?>()?.aggregationService,
    catalog: context.read<CatalogSourcesProvider?>(),
    servers: context.read<MultiServerProvider?>(),
    hidden: context.read<HiddenLibrariesProvider?>(),
  );

  final MediaServerClient? Function(String? serverId) clientFor;
  final DataAggregationService? aggregation;
  final CatalogSourcesProvider? catalog;
  final MultiServerProvider? servers;
  final HiddenLibrariesProvider? hidden;

  MediaServerClient? _client(MediaItem item) => clientFor(item.serverId);

  @override
  Future<MediaItem?> full(MediaItem item) async {
    final client = _client(item);
    if (client == null) return null;
    final fetched = await client.fetchItem(item.id);
    if (fetched == null) return null;
    return mergeFetchedMediaItem(fetched: fetched, existing: item, fallbackServerId: client.serverId);
  }

  @override
  Future<List<MediaItem>> copies(MediaItem item) async {
    final online = servers?.onlineServerIds.toSet();
    await hidden?.ensureInitialized();
    final excluded = hidden?.hiddenLibraryKeys ?? const <String>{};
    bool visible(MediaItem copy) =>
        (online == null || online.contains(copy.serverId)) && !excluded.contains(copy.libraryGlobalKey);
    final known = NgCopyRegistry.instance.siblingsOf(item.globalKey).where(visible).toList();
    final service = aggregation;
    if (service == null) return known;
    if (item.kind == MediaKind.show && servers != null) {
      final result = await service.findByExternalIdsAcrossServers(
        ExternalIds.fromMediaMetadata(item.raw, item.guid),
        kind: item.kind,
        titles: [item.displayTitle],
        year: item.year,
        plexGuid: item.guid,
        serverIds: servers!.expectedServerIds.toSet(),
      );
      return [...known, ...result.items.where(visible)];
    }
    if (item.kind == MediaKind.episode) {
      final showId = item.grandparentId;
      final season = item.parentIndex;
      final episode = item.index;
      if (showId == null || season == null || episode == null) return known;
      final show = await _client(item)?.fetchItem(showId);
      if (show == null || show.kind != MediaKind.show) return known;
      final ids = ExternalIds.fromMediaMetadata(show.raw, show.guid);
      if (!ids.hasCatalogIds && !(show.guid?.startsWith('plex://show/') ?? false)) return known;
      final result = await service.findTitleCopiesAcrossServers(
        TitleQuery.episode(
          showTitle: show.displayTitle,
          showYear: show.year,
          showIds: ids,
          showPlexGuid: show.guid,
          exactShowOnly: true,
          season: season,
          episode: episode,
          ids: ExternalIds.fromMediaMetadata(item.raw, item.guid),
        ),
      );
      return result.items.where(visible).toList();
    }
    if (item.kind != MediaKind.movie) return known;
    final result = await service.findTitleCopiesAcrossServers(
      TitleQuery.movie(
        title: item.title ?? '',
        year: item.year,
        ids: ExternalIds.fromMediaMetadata(item.raw, item.guid),
        plexGuid: item.guid,
      ),
    );
    return [...known, ...result.items.where(visible)];
  }

  @override
  Future<List<MediaItem>> related(MediaItem item) async {
    final hubs = await _client(item)?.fetchRelatedHubs(item.id) ?? const [];
    for (final hub in hubs) {
      if (hub.items.isNotEmpty) return hub.items;
    }
    return const [];
  }

  @override
  Future<List<MediaItem>> extras(MediaItem item) async => await _client(item)?.fetchExtras(item.id) ?? const [];

  @override
  Future<List<MediaItem>> children(MediaItem parent) async =>
      await _client(parent)?.fetchChildren(parent.id) ?? const [];

  @override
  Future<MediaItem?> parent(MediaItem item) async {
    final id = item.parentId;
    return id == null ? null : _client(item)?.fetchItem(id);
  }

  @override
  Future<MediaItem?> onDeck(MediaItem show) async => (await _client(show)?.fetchItemWithOnDeck(show.id))?.onDeckEpisode;

  @override
  Future<bool?> inWatchlist(MediaItem item) async {
    final sources = catalog;
    if (sources == null) return null;
    final candidates = await sources.watchlistCandidatesFor(item, client: _client(item));
    if (candidates.isEmpty) return null;
    return candidates.any((c) => c.source.isOnWatchlist(item.kind, c.ids) == true);
  }

  @override
  Stream<List<MediaRatingSource>> communityRatings(MediaItem item) {
    final sources = catalog;
    if (sources == null) return const Stream.empty();
    return sources.communityRatingsForLibraryItem(item, client: _client(item));
  }
}
