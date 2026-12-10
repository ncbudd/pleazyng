import '../../../media/canonical_video_identity.dart';
import '../../../media/media_item.dart';
import '../../../media/media_kind.dart';

/// Identity keys of a movie or show item: [canonicalVideoIdentitiesForMediaItem]
/// plus `'plex:<guid>'` when [MediaItem.guid] starts with `'plex://'`.
///
/// When [MediaItem.editionTitle] is non-empty, every key gets the suffix
/// `'#ed:<edition lower-case>'` so distinct editions stay separate titles.
Set<String> titleIdentityKeys(MediaItem item) {
  if (item.kind != MediaKind.movie && item.kind != MediaKind.show) {
    return const {};
  }

  final rawKeys = <String>{...canonicalVideoIdentitiesForMediaItem(item)};
  final guid = item.guid;
  if (guid != null && guid.startsWith('plex://')) {
    rawKeys.add('plex:$guid');
  }

  if (rawKeys.isEmpty) return const {};

  final edition = item.editionTitle?.trim().toLowerCase();
  if (edition == null || edition.isEmpty) return rawKeys;

  return {for (final key in rawKeys) '$key#ed:$edition'};
}
