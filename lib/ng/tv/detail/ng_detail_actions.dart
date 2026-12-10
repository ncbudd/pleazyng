import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../../../media/media_item.dart';
import '../../../providers/catalog_sources_provider.dart';
import '../../../services/catalog/library_watchlist_candidates.dart';
import '../../../services/settings_service.dart';
import '../../../services/watch_actions.dart';
import '../../../utils/media_navigation_helper.dart';
import '../../../utils/provider_extensions.dart';
import '../../../utils/video_player_navigation.dart';
import '../../../widgets/media_context_menu.dart';
import '../../core/detail/ng_detail_controller.dart';
import '../../core/detail/ng_play_rule.dart';
import '../../core/detail/ng_versions.dart';
import 'ng_more_panel.dart';

/// What a detail page does. The app version goes through the app's own navigation, player and menu helpers
/// (so parental controls, downloads and Watch Together behave as everywhere else); tests record the calls.
abstract interface class NgDetailActions {
  /// Plays [option] (its copy and version); a copy in progress resumes. Picking one of a copy's versions is
  /// remembered as the title's last choice, as the app's own version picker does.
  void play(BuildContext context, NgVersionOption option);

  /// The version of [copy] the viewer chose last (the app's remembered version for the title), if any.
  Future<int?> savedVersion(MediaItem copy);

  /// Remembers version [index] of [copy] as the one Play starts on; null forgets the choice.
  Future<void> rememberVersion(MediaItem copy, int? index);

  /// The title's own "When I press Play" rule (null when it has none: the global setting applies).
  Future<NgPlayRule?> playRule(MediaItem item);

  /// Saves [rule] for the title; null removes it.
  Future<void> setPlayRule(MediaItem item, NgPlayRule? rule);

  void playEpisode(BuildContext context, MediaItem episode);

  void playTrailer(BuildContext context, MediaItem trailer);

  /// Marks every copy in [copies] watched or not on its server.
  Future<void> setWatched(BuildContext context, List<MediaItem> copies, bool watched);

  /// Adds [item] to, or removes it from, the watchlists that can hold it. Returns whether anything changed.
  Future<bool> setWatchlist(BuildContext context, MediaItem item, bool add);

  void openPerson(BuildContext context, MediaItem title, NgPerson person);

  void openItem(BuildContext context, MediaItem item);

  /// Opens the item menu of the [decorate]d subtree that [focusContext] is in.
  void showMenu(BuildContext focusContext);

  /// Wraps [child] with what the item menu needs; the menu opens as the More panel with [more].
  Widget decorate(BuildContext context, MediaItem item, Widget child, {VoidCallback? onPlayTrailer, NgMoreInfo? more});
}

class AppDetailActions implements NgDetailActions {
  const AppDetailActions();

  @override
  void play(BuildContext context, NgVersionOption option) => unawaited(_play(context, option));

  Future<void> _play(BuildContext context, NgVersionOption option) async {
    final versions = option.copy.mediaVersions ?? const [];
    if (versions.length > 1) {
      await saveMediaVersionPreferenceFor(option.copy, index: option.mediaIndex, versions: versions);
      if (!context.mounted) return;
    }
    await navigateToVideoPlayer(context, metadata: option.copy, selectedMediaIndex: option.mediaIndex);
  }

  @override
  Future<int?> savedVersion(MediaItem copy) async =>
      (await savedMediaVersionPreferenceFor(copy))?.resolveIndex(copy.mediaVersions ?? const []);

  @override
  Future<void> rememberVersion(MediaItem copy, int? index) => index == null
      ? resetSavedMediaVersionPreferenceFor(copy)
      : saveMediaVersionPreferenceFor(copy, index: index, versions: copy.mediaVersions ?? const []);

  @override
  Future<NgPlayRule?> playRule(MediaItem item) async {
    try {
      final settings = await SettingsService.getInstance();
      final raw = settings.read(ngPlayRulesPref)[ngPlayRuleKey(item)];
      return raw == null ? null : NgPlayRule.decode(raw);
    } catch (_) {
      // best-effort: A rule that cannot be read leaves the global setting in charge.
      return null;
    }
  }

  @override
  Future<void> setPlayRule(MediaItem item, NgPlayRule? rule) async {
    final settings = await SettingsService.getInstance();
    final rules = {...settings.read(ngPlayRulesPref)};
    if (rule == null) {
      rules.remove(ngPlayRuleKey(item));
    } else {
      rules[ngPlayRuleKey(item)] = rule.encoded;
    }
    await settings.write(ngPlayRulesPref, rules);
  }

  @override
  void playEpisode(BuildContext context, MediaItem episode) =>
      unawaited(navigateToVideoPlayer(context, metadata: episode));

  @override
  void playTrailer(BuildContext context, MediaItem trailer) =>
      unawaited(navigateToVideoPlayer(context, metadata: trailer, resolveWatchState: false));

  @override
  Future<void> setWatched(BuildContext context, List<MediaItem> copies, bool watched) async {
    for (final copy in copies) {
      if (!context.mounted) return;
      await WatchActions.setWatched(context, copy, watched: watched);
    }
  }

  @override
  Future<bool> setWatchlist(BuildContext context, MediaItem item, bool add) async {
    final catalog = context.read<CatalogSourcesProvider?>();
    if (catalog == null) return false;
    final client = context.getMediaClientForItemOrNull(item);
    final candidates = await catalog.watchlistCandidatesFor(item, client: client);
    var changed = false;
    for (final candidate in candidates) {
      if (await mutateWatchlistMembership(item.kind, candidate, add: add)) changed = true;
    }
    return changed;
  }

  @override
  void openPerson(BuildContext context, MediaItem title, NgPerson person) {
    final id = person.id;
    final serverId = title.serverId;
    if (id == null || serverId == null) return;
    unawaited(
      navigateToPersonMedia(
        context,
        personId: id,
        name: person.name,
        thumbPath: person.thumbPath,
        characterName: person.role,
        serverId: serverId,
        serverName: title.serverName,
        backend: title.backend,
      ),
    );
  }

  @override
  void openItem(BuildContext context, MediaItem item) => unawaited(navigateToMediaItem(context, item));

  @override
  void showMenu(BuildContext focusContext) =>
      focusContext.findAncestorStateOfType<MediaContextMenuState>()?.showContextMenu(focusContext);

  @override
  Widget decorate(
    BuildContext context,
    MediaItem item,
    Widget child, {
    VoidCallback? onPlayTrailer,
    NgMoreInfo? more,
  }) => MediaContextMenu(
    item: item,
    onPlayTrailer: onPlayTrailer,
    presenter: more == null
        ? null
        : (context, _, choices) => showNgMorePanel(context, title: item.displayTitle, info: more, choices: choices),
    child: child,
  );
}
