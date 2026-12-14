import '../../../media/canonical_video_identity.dart';
import '../../../media/media_item.dart';
import '../../../media/media_kind.dart';

/// Returns the title-level identity key for [item], used to de-duplicate Home rows.
String homeTitleKey(MediaItem item) {
  final server = item.serverId ?? '';
  switch (item.kind) {
    case MediaKind.episode:
      return 'show:$server:${item.grandparentId ?? item.parentId ?? item.id}';
    case MediaKind.season:
      return 'show:$server:${item.parentId ?? item.id}';
    case MediaKind.show:
      return 'show:$server:${item.id}';
    default:
      final guid = item.guid;
      if (guid != null && guid.startsWith('plex://')) {
        return 'guid:$guid';
      }
      final canonicalIds = canonicalVideoIdentitiesForMediaItem(item);
      if (canonicalIds.isNotEmpty) {
        final firstId = canonicalIds.reduce((a, b) => a.compareTo(b) <= 0 ? a : b);
        return 'id:$firstId';
      }
      return 'item:${item.globalKey}';
  }
}
