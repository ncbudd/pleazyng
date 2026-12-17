import '../detail/ng_more_panel.dart' show ngItemMenuPresenter;
import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../../media/media_item.dart';
import '../../../media/media_kind.dart';
import '../../../utils/media_navigation_helper.dart';
import '../../../widgets/media_context_menu.dart';

/// What Home does with a title. The app version opens the existing detail page, player and card menu;
/// tests record the calls instead.
abstract interface class NgHomeActions {
  /// A card was selected: Keep watching follows the Continue Watching setting (play or details), every
  /// other row opens the title.
  void open(BuildContext context, MediaItem item, {required bool keepWatching});

  /// The Play key, or the spotlight's Play.
  void play(BuildContext context, MediaItem item);

  void details(BuildContext context, MediaItem item);

  /// Opens the card menu for the card whose focus context is [focusContext].
  void showMenu(BuildContext focusContext);

  /// Wraps a card with what the menu needs.
  Widget decorate(
    BuildContext context,
    MediaItem item, {
    required bool keepWatching,
    required VoidCallback onRemovedFromKeepWatching,
    required Widget child,
  });

  /// Stand-in artwork, or null for the real images.
  Widget? artworkFor(MediaItem item);
}

class AppHomeActions implements NgHomeActions {
  const AppHomeActions();

  @override
  void open(BuildContext context, MediaItem item, {required bool keepWatching}) =>
      unawaited(navigateToMediaItem(context, item, playDirectly: keepWatching));

  @override
  void play(BuildContext context, MediaItem item) =>
      unawaited(navigateToMediaItem(context, item, playDirectly: true, forcePlay: true));

  @override
  void details(BuildContext context, MediaItem item) {
    if (item.kind == MediaKind.episode) {
      unawaited(navigateToMediaItemDetails(context, item));
    } else {
      unawaited(navigateToMediaItem(context, item));
    }
  }

  @override
  void showMenu(BuildContext focusContext) =>
      focusContext.findAncestorStateOfType<MediaContextMenuState>()?.showContextMenu(focusContext);

  @override
  Widget decorate(
    BuildContext context,
    MediaItem item, {
    required bool keepWatching,
    required VoidCallback onRemovedFromKeepWatching,
    required Widget child,
  }) => MediaContextMenu(
    item: item,
    presenter: ngItemMenuPresenter(item),
    isInContinueWatching: keepWatching,
    onRemoveFromContinueWatching: keepWatching ? onRemovedFromKeepWatching : null,
    child: child,
  );

  @override
  Widget? artworkFor(MediaItem item) => null;
}
