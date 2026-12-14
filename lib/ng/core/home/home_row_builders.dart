import '../../../media/media_hub.dart';
import '../../../media/media_item.dart';
import '../../../media/media_kind.dart';
import 'home_row.dart';
import 'home_title_key.dart';

final RegExp _nonAlnum = RegExp(r'[^a-z0-9]+');

String _compact(String value) => value.toLowerCase().replaceAll(_nonAlnum, '');

/// Builds the Keep Watching item list with active-progress items first, de-duplicated per title.
List<MediaItem> buildKeepWatching(List<MediaItem> onDeck, {int max = 20}) {
  if (max <= 0 || onDeck.isEmpty) return const [];
  final ordered = [
    for (final item in onDeck)
      if (item.hasActiveProgress) item,
    for (final item in onDeck)
      if (!item.hasActiveProgress) item,
  ];
  final seen = <String>{};
  final result = <MediaItem>[];
  for (final item in ordered) {
    if (!seen.add(homeTitleKey(item))) continue;
    result.add(item);
    if (result.length >= max) break;
  }
  return result;
}

/// Returns whether [hub] represents a recently-added / latest server hub.
bool isRecentlyAddedHub(MediaHub hub) {
  final identifier = hub.identifier;
  if (identifier != null && identifier.toLowerCase().endsWith('.recent')) {
    return true;
  }
  final values = [hub.id, identifier, hub.title].whereType<String>().map(_compact);
  return values.any((v) => v.contains('recentlyadded') || v == 'latest' || v.contains('latestin'));
}

/// Builds the Just Added Movies list from recently-added [hubs], sorted by `addedAt` descending.
List<MediaItem> buildJustAddedMovies(List<MediaHub> hubs, {int max = 30}) {
  if (max <= 0 || hubs.isEmpty) return const [];
  final items = _collectRecentlyAdded(hubs, acceptsKind: (kind) => kind == MediaKind.movie);
  return items.length <= max ? items : items.sublist(0, max);
}

/// Collects show-level [homeTitleKey]s for shows the user has started or tracked on deck.
Set<String> watchedShowKeys(List<MediaItem> onDeck, List<MediaHub> hubs) {
  final keys = <String>{};
  for (final item in onDeck) {
    if (item.kind == MediaKind.episode || item.kind == MediaKind.season || item.kind == MediaKind.show) {
      keys.add(homeTitleKey(item));
    }
  }
  for (final hub in hubs) {
    for (final item in hub.items) {
      if ((item.kind == MediaKind.show || item.kind == MediaKind.season) && (item.viewedLeafCount ?? 0) > 0) {
        keys.add(homeTitleKey(item));
      }
    }
  }
  return keys;
}

/// Builds the New Episodes list, preferring shows in [watchedShowKeys] when at least 6 match.
({List<MediaItem> items, bool personal}) buildNewEpisodes(
  List<MediaHub> hubs, {
  required Set<String> watchedShowKeys,
  int max = 30,
}) {
  final all = _collectRecentlyAdded(
    hubs,
    acceptsKind: (kind) => kind == MediaKind.episode || kind == MediaKind.season || kind == MediaKind.show,
  );
  final personal = [
    for (final item in all)
      if (watchedShowKeys.contains(homeTitleKey(item))) item,
  ];
  if (personal.length >= 6) {
    final capped = max <= 0 ? const <MediaItem>[] : (personal.length <= max ? personal : personal.sublist(0, max));
    return (items: capped, personal: true);
  }
  final capped = max <= 0 ? const <MediaItem>[] : (all.length <= max ? all : all.sublist(0, max));
  return (items: capped, personal: false);
}

/// Returns whether [hub] has items and is not predominantly music or photo content.
bool isBrowsableVideoHub(MediaHub hub) {
  if (hub.items.isEmpty) return false;
  var nonVideoCount = 0;
  for (final item in hub.items) {
    if (item.kind.isMusic || item.kind.isPhotoContent) {
      nonVideoCount++;
    }
  }
  return nonVideoCount * 2 <= hub.items.length;
}

/// Keep all populated shelves except viewing rows and video rows already built separately.
List<MediaHub> passThroughHubs(List<MediaHub> hubs) {
  return [
    for (final hub in hubs)
      if (!hub.isContinueWatchingHub &&
          !hub.isNextUpHub &&
          hub.items.isNotEmpty &&
          (!isRecentlyAddedHub(hub) || !isBrowsableVideoHub(hub)))
        hub,
  ];
}

/// Selects the card shape for [hub]: landscape when more than half of items are episodes or clips, else poster.
HomeCardShape shapeForHub(MediaHub hub) {
  var wideCount = 0;
  for (final item in hub.items) {
    if (item.kind == MediaKind.episode || item.kind == MediaKind.clip) {
      wideCount++;
    }
  }
  return wideCount * 2 > hub.items.length ? HomeCardShape.landscape : HomeCardShape.poster;
}

List<MediaItem> _collectRecentlyAdded(List<MediaHub> hubs, {required bool Function(MediaKind kind) acceptsKind}) {
  final seen = <String>{};
  final collected = <(int, MediaItem)>[];
  var order = 0;
  for (final hub in hubs) {
    if (hub.isContinueWatchingHub || hub.isNextUpHub || !isRecentlyAddedHub(hub)) continue;
    for (final item in hub.items) {
      if (!acceptsKind(item.kind)) continue;
      if (!seen.add(homeTitleKey(item))) continue;
      collected.add((order++, item));
    }
  }
  collected.sort((a, b) {
    final addedA = a.$2.addedAt;
    final addedB = b.$2.addedAt;
    if (addedA != addedB) {
      if (addedA == null) return 1;
      if (addedB == null) return -1;
      return addedB.compareTo(addedA);
    }
    return a.$1.compareTo(b.$1);
  });
  return [for (final entry in collected) entry.$2];
}
