import '../../../media/canonical_video_identity.dart';
import '../../../media/media_item.dart';
import '../../../media/media_kind.dart';

/// Identity keys of a movie or show item: [canonicalVideoIdentitiesForMediaItem]
/// plus `'plex:<guid>'` when [MediaItem.guid] starts with `'plex://'`.
///
/// Editions and 3D copies share the same keys: they are copies of one title.
Set<String> titleIdentityKeys(MediaItem item) {
  if (item.kind != MediaKind.movie && item.kind != MediaKind.show) {
    return const {};
  }

  final rawKeys = <String>{...canonicalVideoIdentitiesForMediaItem(item)};
  final guid = item.guid;
  if (guid != null && guid.startsWith('plex://')) {
    rawKeys.add('plex:$guid');
  }

  return rawKeys.isEmpty ? const {} : rawKeys;
}
