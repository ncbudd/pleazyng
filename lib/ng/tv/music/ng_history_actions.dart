import 'package:flutter/material.dart';

import '../../../media/media_item.dart';
import '../../../services/music/music_playback_service.dart';
import '../../../utils/music_navigation.dart';
import '../../../widgets/media_context_menu.dart';
import '../../core/music/ng_history_model.dart';
import '../detail/ng_more_panel.dart';

/// What the history page does besides drawing: plays, shows the track menu. Tests record the calls.
abstract class NgHistoryActions {
  const NgHistoryActions();

  Future<void> play(BuildContext context, NgHistoryTab tab, NgHistoryEntry entry);

  /// Plays every entry of [entries] again, in order.
  Future<void> playAll(BuildContext context, NgHistoryTab tab, List<NgHistoryEntry> entries);

  Widget decorate(BuildContext context, MediaItem item, Widget child) => child;

  void showMenu(BuildContext focusContext) {}

  Widget? artworkFor(MediaItem item) => null;
}

class AppNgHistoryActions extends NgHistoryActions {
  const AppNgHistoryActions({this.serverPlay});

  /// Plays a server-history entry (it must be fetched and checked first); set by the app source.
  final Future<void> Function(BuildContext context, NgHistoryEntry entry)? serverPlay;

  @override
  Future<void> play(BuildContext context, NgHistoryTab tab, NgHistoryEntry entry) async {
    if (tab == NgHistoryTab.everywhere && serverPlay != null) return serverPlay!(context, entry);
    await playTrackWithAlbumContext(context, entry.item);
  }

  @override
  Future<void> playAll(BuildContext context, NgHistoryTab tab, List<NgHistoryEntry> entries) async {
    if (entries.isEmpty) return;
    await playTracks(
      context,
      tracks: [for (final e in entries) e.item],
      playContext: MusicPlayContext(title: entries.first.item.displayTitle, kind: MusicPlayContextKind.tracks),
    );
  }

  @override
  Widget decorate(BuildContext context, MediaItem item, Widget child) => MediaContextMenu(
    item: item,
    presenter: (context, _, choices) => showNgMorePanel(
      context,
      title: item.displayTitle,
      info: NgMoreInfo(subtitle: item.trackArtistTitle ?? ''),
      choices: choices,
    ),
    child: child,
  );

  @override
  void showMenu(BuildContext focusContext) =>
      focusContext.findAncestorStateOfType<MediaContextMenuState>()?.showContextMenu(focusContext);
}
