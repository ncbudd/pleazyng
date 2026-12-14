import 'package:flutter/widgets.dart';

import '../../../media/ids.dart';
import '../../../media/library_query.dart';
import '../../../media/media_item.dart';
import '../../../media/media_server_client.dart';
import '../../../services/media_list_playback_launcher.dart';

import '../../../utils/provider_extensions.dart';
import 'ng_list_controller.dart';

/// [NgListSource] on the app's media client for the subject's server, and the app's own playback launcher (a
/// Plex play queue, or the local queue on Jellyfin and Emby).
class AppListSource implements NgPagedListSource {
  AppListSource(this.context);

  final BuildContext context;

  static const int _pageSize = 200;

  MediaServerClient _client(NgListSubject subject) {
    final id = serverIdOrNull(subject.serverId);
    if (id == null) throw StateError('Missing list owner');
    return context.getMediaClientForServer(id);
  }

  @override
  Future<LibraryPage<MediaItem>> page(NgListSubject subject, int offset) async {
    final client = _client(subject);
    final page =
        await (subject.isPlaylist
                ? client.fetchPlaylistPage(subject.id, start: offset, size: _pageSize)
                : client.fetchCollectionPage(
                    subject.id,
                    start: offset,
                    size: _pageSize,
                    libraryId: subject.collection?.libraryId,
                    libraryTitle: subject.collection?.libraryTitle,
                  ))
            .timeout(const Duration(seconds: 30));
    if (!context.mounted ||
        !identical(client, _client(subject)) ||
        page.items.any((item) => item.serverId != null && item.serverId != subject.serverId)) {
      throw StateError('List source changed');
    }
    return page;
  }

  @override
  Future<List<MediaItem>> items(NgListSubject subject) =>
      drainPages((offset, _) => page(subject, offset), pageSize: _pageSize);

  @override
  Future<void> play(NgListSubject subject, {required bool shuffle, MediaItem? start}) async {
    _client(subject);
    final launcher = MediaListPlaybackLauncher.forItem(context, subject.record);
    await launcher.launchFromCollectionOrPlaylist(item: subject.record, shuffle: shuffle, startItem: start);
  }
}
