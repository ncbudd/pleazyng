import '../media/media_item.dart';
import '../media/media_kind.dart';
import '../media/media_server_client.dart';
import '../media/title_copies.dart';
import '../providers/hidden_libraries_provider.dart';
import '../providers/multi_server_provider.dart';
import '../utils/external_ids.dart';
import 'data_aggregation_service.dart';

/// Library pages on touch, desktop and TV resolve the same playable copies.
/// Only the active profile's reachable, visible sources can contribute.
Future<List<MediaItem>> findTitleDetailCopies(
  MediaItem item, {
  required MediaServerClient? Function(String? serverId) clientFor,
  required DataAggregationService? aggregation,
  required MultiServerProvider? servers,
  required HiddenLibrariesProvider? hidden,
  Iterable<MediaItem> registered = const [],
}) async {
  await hidden?.ensureInitialized();

  bool visible(MediaItem copy) =>
      (servers == null || servers.onlineServerIds.contains(copy.serverId)) &&
      !(hidden?.hiddenLibraryKeys.contains(copy.libraryGlobalKey) ?? false);
  final known = registered.where(visible).toList();
  final service = aggregation;
  if (service == null) return known;
  if (item.kind == MediaKind.show && servers != null) {
    final result = await service.findByExternalIdsAcrossServers(
      ExternalIds.fromMediaMetadata(item.raw, item.guid),
      kind: item.kind,
      titles: [item.displayTitle],
      year: item.year,
      plexGuid: item.guid,
      serverIds: servers.expectedServerIds.toSet(),
    );
    return [...known, ...result.items.where(visible)];
  }
  if (item.kind == MediaKind.episode) {
    final showId = item.grandparentId;
    final season = item.parentIndex;
    final episode = item.index;
    if (showId == null || season == null || episode == null) return known;
    final show = await clientFor(item.serverId)?.fetchItem(showId);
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
