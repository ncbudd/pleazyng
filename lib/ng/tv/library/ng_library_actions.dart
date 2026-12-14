import '../detail/ng_more_panel.dart' show ngItemMenuPresenter;
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../i18n/strings.g.dart';
import '../../../karaoke/karaoke_screen.dart';
import '../../../media/ids.dart';
import '../../../media/library_query.dart';
import '../../../media/media_item.dart';
import '../../../media/media_kind.dart';
import '../../../media/media_library.dart';
import '../../../providers/multi_server_provider.dart';
import '../discovery/ng_find_next_screen.dart';
import '../../../screens/sources/sources_screen.dart';
import '../../../services/bulk_watch_actions.dart';
import '../../../services/media_list_playback_launcher.dart';
import '../../../services/settings_service.dart';
import '../../../services/watch_actions.dart';
import '../../../utils/app_logger.dart';
import '../../../utils/dialogs.dart';
import '../../../utils/media_navigation_helper.dart';
import '../../../utils/snackbar_helper.dart';
import '../../../widgets/library_management_sheet.dart';
import '../../../widgets/media_context_menu.dart';

/// An episode in a Recommended row (Recently added, ...) is drawn with its SHOW poster, so OK opens the show, as
/// the poster says; Continue Watching rows keep their own action. His `episodeAction` setting set to details keeps
/// the episode itself.
bool ngOpensShowForEpisode(MediaItem item, {required bool continueRow, EpisodeAction? episodeAction}) {
  if (item.kind != MediaKind.episode || item.grandparentId == null || continueRow) return false;
  final action = episodeAction ?? SettingsService.instanceOrNull?.read(SettingsService.episodeAction);
  return action != EpisodeAction.details;
}

/// The show an episode belongs to, as far as its row knows it (the page loads the rest).
MediaItem ngShowOfEpisode(MediaItem episode) =>
    MediaItem(
      id: episode.grandparentId!,
      backend: episode.backend,
      kind: MediaKind.show,
      libraryId: episode.libraryId,
      libraryTitle: episode.libraryTitle,
      serverId: episode.serverId,
      serverName: episode.serverName,
    ).copyWith(
      title: episode.grandparentTitle,
      thumbPath: episode.grandparentThumbPath,
      artPath: episode.grandparentArtPath,
    );

/// What the NG library page does to the app; tests replace it.
abstract interface class NgLibraryActions {
  /// Opens a title, collection or playlist.
  void open(BuildContext context, Object item, {bool details = false});

  /// Plays a title (the remote's Play key).
  void play(BuildContext context, MediaItem item);

  /// The title's long-press menu (Keith's media context menu).
  void showMenu(BuildContext focusContext);

  /// Wraps a card so its menu can open.
  ///
  /// [continueWatching] adds "Remove from Continue Watching" to the menu; [onChanged] runs after the menu changed the
  /// title (watched marks, removal) so the page can reload its rows (parity with Keith's Recommended tab).
  Widget decorate(
    BuildContext context,
    MediaItem item,
    Widget child, {
    bool continueWatching = false,
    VoidCallback? onChanged,
  });

  /// Replaces network art (tests).
  Widget? artworkFor(MediaItem item);

  /// Marks [items] watched or unwatched (every copy), confirming first for shows and for unwatched (P4); returns
  /// whether anything changed.
  Future<bool> markWatched(BuildContext context, List<MediaItem> items, {required bool watched});

  void manageLibraries(BuildContext context);
  void karaoke(BuildContext context);
  void findNext(BuildContext context, String libraryGlobalKey);
  void filesAndFolders(BuildContext context);
  Future<void> playRandom(BuildContext context, MediaLibrary library);
  bool canShuffle(MediaLibrary library);
  Future<void> shuffle(BuildContext context, MediaLibrary library);
}

/// [NgLibraryActions] over Keith's navigation, menus and watch actions.
class AppLibraryActions implements NgLibraryActions {
  const AppLibraryActions();

  @override
  void open(BuildContext context, Object item, {bool details = false}) {
    if (details && item is MediaItem) {
      unawaited(navigateToMediaItemDetails(context, item));
    } else {
      unawaited(navigateToMediaItem(context, item));
    }
  }

  @override
  void play(BuildContext context, MediaItem item) =>
      unawaited(navigateToMediaItem(context, item, playDirectly: true, forcePlay: true));

  @override
  void showMenu(BuildContext focusContext) =>
      focusContext.findAncestorStateOfType<MediaContextMenuState>()?.showContextMenu(focusContext);

  @override
  Widget decorate(
    BuildContext context,
    MediaItem item,
    Widget child, {
    bool continueWatching = false,
    VoidCallback? onChanged,
  }) => MediaContextMenu(
    item: item,
    presenter: ngItemMenuPresenter(item),
    isInContinueWatching: continueWatching,
    onRemoveFromContinueWatching: continueWatching ? onChanged : null,
    onRefresh: onChanged == null ? null : (_) => onChanged(),
    child: child,
  );

  @override
  Widget? artworkFor(MediaItem item) => null;

  // Ported from lib/screens/libraries/tabs/library_browse_tab.dart @ 18f5ac413 (_markSelection).
  @override
  Future<bool> markWatched(BuildContext context, List<MediaItem> items, {required bool watched}) async {
    if (items.isEmpty) return false;
    final action = watched ? t.mediaMenu.markAsWatched : t.mediaMenu.markAsUnwatched;
    final affectsDescendants = items.any((item) => item.kind == MediaKind.show || item.kind == MediaKind.season);
    if (affectsDescendants || !watched) {
      final confirmed = await showConfirmDialog(
        context,
        title: action,
        message: [
          t.libraries.selection.confirmCount(count: items.length),
          if (affectsDescendants) t.libraries.selection.confirmDescendants,
          if (!watched) t.libraries.selection.confirmUnwatched,
        ].join('\n\n'),
        confirmText: action,
      );
      if (!confirmed || !context.mounted) return false;
    }
    final result = await markBulkWatched(
      items,
      mark: (item) => WatchActions.setWatched(context, item, watched: watched, offline: false),
      isCurrent: () => context.mounted,
      onSuccess: (_, _) {},
    );
    if (!context.mounted) return result.succeeded > 0;
    if (result.failed.isEmpty) {
      showSuccessSnackBar(context, t.libraries.selection.completed(count: result.succeeded));
    } else {
      showErrorSnackBar(
        context,
        t.libraries.selection.partialFailure(succeeded: result.succeeded, failed: result.failed.length),
      );
    }
    return result.succeeded > 0;
  }

  @override
  void manageLibraries(BuildContext context) => unawaited(showLibraryManagementSheet(context));

  @override
  void karaoke(BuildContext context) => unawaited(openKaraoke(context));

  @override
  void findNext(BuildContext context, String libraryGlobalKey) => unawaited(
    Navigator.push(context, MaterialPageRoute(builder: (_) => NgFindNextScreen(libraryGlobalKey: libraryGlobalKey))),
  );

  @override
  void filesAndFolders(BuildContext context) =>
      unawaited(Navigator.push(context, MaterialPageRoute(builder: (_) => const SourcesScreen())));

  // Ported from lib/screens/libraries/libraries_screen.dart @ 18f5ac413 (_pickRandomMovie).
  @override
  Future<void> playRandom(BuildContext context, MediaLibrary library) async {
    final serverId = serverIdOrNull(library.serverId);
    if (serverId == null) return;
    final client = context.read<MultiServerProvider>().getClientForServer(serverId);
    if (client == null) {
      showErrorSnackBar(context, t.errors.noClientAvailable);
      return;
    }
    try {
      final firstPage = await client.fetchLibraryPagedContent(
        library.id,
        query: const LibraryQuery(kind: MediaKind.movie, limit: 1),
        libraryKind: library.kind,
      );
      if (!context.mounted) return;
      if (firstPage.totalCount <= 0 || firstPage.items.isEmpty) {
        showAppSnackBar(context, t.hubDetail.noItemsFound);
        return;
      }
      final offset = math.Random().nextInt(firstPage.totalCount);
      final page = offset == 0
          ? firstPage
          : await client.fetchLibraryPagedContent(
              library.id,
              query: LibraryQuery(kind: MediaKind.movie, offset: offset, limit: 1),
              libraryKind: library.kind,
            );
      if (!context.mounted) return;
      final movie = page.items.firstOrNull;
      if (movie == null) {
        showAppSnackBar(context, t.hubDetail.noItemsFound);
        return;
      }
      await navigateToMediaItem(context, movie, playDirectly: true);
    } catch (error, stackTrace) {
      appLogger.w('Random movie selection failed', error: error, stackTrace: stackTrace);
      if (context.mounted) showErrorSnackBar(context, t.libraries.randomPickFailed);
    }
  }

  @override
  bool canShuffle(MediaLibrary library) => MediaListPlaybackLauncher.canShuffleLibrary(library);

  // Ported from lib/screens/libraries/libraries_screen.dart @ 18f5ac413 (_shuffleLibrary).
  @override
  Future<void> shuffle(BuildContext context, MediaLibrary library) async {
    try {
      final result = await MediaListPlaybackLauncher.shuffleLibrary(context, library);
      if (context.mounted && result is PlayQueueEmpty) showAppSnackBar(context, t.hubDetail.noItemsFound);
    } catch (error, stackTrace) {
      appLogger.w('Library shuffle failed', error: error, stackTrace: stackTrace);
      if (context.mounted) showErrorSnackBar(context, t.libraries.randomPickFailed);
    }
  }
}
