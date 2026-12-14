import 'package:flutter/widgets.dart';

import '../../../media/ids.dart';
import '../../../media/library_query.dart';
import '../../../media/media_item.dart';
import '../../../media/media_server_client.dart';
import '../../../services/media_list_playback_launcher.dart';
import '../../../services/playlist_items_loader.dart';
import '../../../utils/provider_extensions.dart';
import 'ng_list_controller.dart';

/// [NgListSource] on the app's media client for the subject's server, and the app's own playback launcher (a
/// Plex play queue, or the local queue on Jellyfin and Emby).
class AppListSource implements NgListSource {
  AppListSource(this.context);

  final BuildContext context;

  /// The most items one page lists.
  static const int maxItems = 2000;

  MediaServerClient _client(NgListSubject subject) {
    final id = serverIdOrNull(subject.serverId);
    if (id == null) throw StateError('Missing list owner');
    return context.getMediaClientForServer(id);
  }

  @override
  Future<List<MediaItem>> items(NgListSubject subject) async {
    final client = _client(subject);
    if (subject.isPlaylist) {
      final all = await fetchAllPlaylistItems(client, subject.id);
      return all.length > maxItems ? all.sublist(0, maxItems) : all;
    }
    final collection = subject.collection!;
    final out = <MediaItem>[];
    const pageSize = 200;
    while (out.length < maxItems) {
      final LibraryPage<MediaItem> page = await client.fetchCollectionPage(
        collection.id,
        start: out.length,
        size: pageSize,
        libraryId: collection.libraryId,
        libraryTitle: collection.libraryTitle,
      );
      out.addAll(page.items);
      if (page.items.length < pageSize || out.length >= page.totalCount) break;
    }
    return out;
  }

  @override
  Future<void> play(NgListSubject subject, {required bool shuffle, MediaItem? start}) async {
    _client(subject);
    final launcher = MediaListPlaybackLauncher.forItem(context, subject.record);
    await launcher.launchFromCollectionOrPlaylist(item: subject.record, shuffle: shuffle, startItem: start);
  }
}
