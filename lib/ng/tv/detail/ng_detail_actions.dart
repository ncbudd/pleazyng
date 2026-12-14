import '../../../profiles/active_profile_provider.dart';
import '../../../services/playback_subtitle_resolver.dart';
import '../../../media/media_source_info.dart';
import '../../../services/media_list_playback_launcher.dart';
import 'dart:async';

import 'package:flutter/material.dart' show MaterialPageRoute;
import 'package:flutter/widgets.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../../i18n/strings.g.dart';
import '../../../media/media_kind.dart';
import '../../../mpv/mpv.dart' show AudioTrack, SubtitleTrack;
import '../../../screens/media_detail/pre_play_tracks.dart';
import '../../../screens/external_access_screen.dart';
import '../../../screens/remote_streams/remote_stream_picker_screen.dart';
import '../../../screens/settings/remote_streaming_settings_screen.dart';
import '../../../services/external_access_directory.dart';
import '../../../services/remote_streams/remote_stream_models.dart';
import '../../../services/remote_streams/remote_streaming_provider.dart';
import '../../../utils/apple_store_profile.dart';
import '../../../utils/external_ids.dart';
import '../../../utils/snackbar_helper.dart';
import '../../../widgets/seerr_title_action.dart';
import '../search/ng_search_request.dart';

import '../../../media/media_item.dart';
import '../../../providers/catalog_sources_provider.dart';
import '../../../services/catalog/library_watchlist_candidates.dart';
import '../../../providers/account_preferences_controller.dart';
import '../../../services/playback_track_preview.dart';
import '../../../services/settings_service.dart';
import '../../../services/watch_actions.dart';
import '../../../utils/media_navigation_helper.dart';
import '../../../utils/provider_extensions.dart';
import '../../../utils/video_player_navigation.dart';
import '../../../widgets/media_context_menu.dart';
import '../../core/detail/ng_detail_controller.dart';
import '../../core/detail/ng_extras.dart';
import '../../core/detail/ng_play_rule.dart';
import '../../core/detail/ng_versions.dart';
import 'ng_detail_route.dart';
import 'ng_more_panel.dart';
import 'ng_version_pick.dart';

/// What a detail page does. The app version goes through the app's own navigation, player and menu helpers
/// (so parental controls, downloads and Watch Together behave as everywhere else); tests record the calls.
/// The two things the "gone" page may offer, each null when it is not available. They run with the page's
/// own context.
class NgGoneOffers {
  const NgGoneOffers({this.lookFor, this.request});

  static const none = NgGoneOffers();

  final void Function(BuildContext context)? lookFor;
  final void Function(BuildContext context)? request;
}

abstract interface class NgDetailActions {
  /// Plays [option] (its copy and version); a copy in progress resumes. Picking one of a copy's versions is
  /// remembered as the title's last choice, as the app's own version picker does.
  void play(BuildContext context, NgVersionOption option);

  /// The version of [copy] the viewer chose last (the app's remembered version for the title), if any.
  Future<int?> savedVersion(MediaItem copy);

  /// The quiet line for the page: the audio and subtitles Play will start with for [item] ("Audio English ·
  /// Atmos 5.1 · Subtitles Off"), from the app's own track ladder; null when the server has no track rows (or
  /// cannot be asked). [mediaIndex] is the copy's version when the page knows it.
  ///
  /// [short] gives the two-word summary for the pill ("English · Off") instead of the full line.
  Future<String?> playbackTracksLine(BuildContext context, MediaItem item, {int? mediaIndex, bool short = false});

  /// Opens the real audio and subtitle chooser (the one "Choose tracks before playback" uses) for [item]. A choice
  /// is kept: Play, Resume and Start over for [item] start with it, and [playbackTracksLine] reports it. Completes
  /// with whether the viewer chose (false: Cancel, Back, or the server has no track rows).
  Future<bool> chooseAudioAndSubtitles(BuildContext context, MediaItem item, {int? mediaIndex});

  /// Remembers version [index] of [copy] as the one Play starts on; null forgets the choice.
  Future<void> rememberVersion(MediaItem copy, int? index);

  /// The title's own "When I press Play" rule (null when it has none: the global setting applies).
  Future<NgPlayRule?> playRule(MediaItem item);

  /// Saves [rule] for the title; null removes it.
  Future<void> setPlayRule(MediaItem item, NgPlayRule? rule);

  Future<void> shuffleSeason(BuildContext context, MediaItem season);
  void playEpisode(BuildContext context, MediaItem episode);

  /// Plays [item] from the beginning although it is in progress (the item menu's "Play from beginning"), on
  /// version [mediaIndex] when given.
  void playFromStart(BuildContext context, MediaItem item, {int? mediaIndex});

  /// More > Version & Quality for a title with several copies: [option] is the version picked; the quality step
  /// (when the server can transcode) and playback follow as in his flow.
  Future<bool> playVersionAndQuality(BuildContext context, NgVersionOption option);

  void playTrailer(BuildContext context, MediaItem trailer);

  /// Marks every copy in [copies] watched or not on its server.
  Future<void> setWatched(BuildContext context, List<MediaItem> copies, bool watched);

  /// Adds [item] to, or removes it from, the watchlists that can hold it. Returns whether anything changed.
  Future<bool> setWatchlist(BuildContext context, MediaItem item, bool add);

  void openPerson(BuildContext context, MediaItem title, NgPerson person);

  void openItem(BuildContext context, MediaItem item);

  /// Opens the season page of the show [show] holds (its chosen season). Completes when the page is left.
  Future<void> openSeason(BuildContext context, NgDetailController show);

  /// Opens the episode's own page; completes with whether its watched state changed there.
  Future<bool> openEpisode(BuildContext context, MediaItem episode);

  /// Opens the item menu of the [decorate]d subtree that [focusContext] is in.
  void showMenu(BuildContext focusContext);

  /// Wraps [child] with what the item menu needs; the menu opens as the More panel with [more].
  Widget decorate(
    BuildContext context,
    MediaItem item,
    Widget child, {
    VoidCallback? onPlayTrailer,
    NgMoreInfo? more,
    NgExtras? extras,
    MediaItem? streamItem,
  });

  /// The title's bonus extras, or null when it cannot have any. The page loads them and disposes the handle.
  NgExtras? extras(BuildContext context, MediaItem item);

  /// What the "gone" page can offer for [item], which the server no longer has: look it up in the libraries
  /// again, and request it from the connected Seerr. An offer is null when it is not available.
  Future<NgGoneOffers> goneOffers(BuildContext context, MediaItem item);
}

/// Asks "Choose tracks before playback" for [item] ([choosePlaybackTracksFor] in the app).
typedef NgChooseTracks =
    Future<PrePlaybackTrackChoice> Function(BuildContext context, MediaItem item, {int? mediaIndex});

/// Opens the chooser whatever the setting says, to set the pick only: Done, not Play ([choosePlaybackTracksFor]
/// with force and chooseOnly).
typedef NgChooseTracksNow =
    Future<PrePlaybackTrackChoice> Function(BuildContext context, MediaItem item, {int? mediaIndex});

Future<PrePlaybackTrackChoice> _chooseNow(BuildContext context, MediaItem item, {int? mediaIndex}) =>
    choosePlaybackTracksFor(context, item, mediaIndex: mediaIndex, force: true, chooseOnly: true);

/// Starts the player for [metadata] ([navigateToVideoPlayer] in the app).
typedef NgLaunchPlayer =
    Future<bool?> Function(
      BuildContext context, {
      required MediaItem metadata,
      AudioTrack? preferredAudioTrack,
      SubtitleTrack? preferredSubtitleTrack,
      int? selectedMediaIndex,
      bool resolveWatchState,
    });

Future<bool?> _launchPlayer(
  BuildContext context, {
  required MediaItem metadata,
  AudioTrack? preferredAudioTrack,
  SubtitleTrack? preferredSubtitleTrack,
  int? selectedMediaIndex,
  bool resolveWatchState = true,
}) => navigateToVideoPlayer(
  context,
  metadata: metadata,
  preferredAudioTrack: preferredAudioTrack,
  preferredSubtitleTrack: preferredSubtitleTrack,
  selectedMediaIndex: selectedMediaIndex,
  resolveWatchState: resolveWatchState,
);

class AppDetailActions implements NgDetailActions {
  const AppDetailActions({
    this.chooseTracks = choosePlaybackTracksFor,
    this.chooseNow = _chooseNow,
    this.launch = _launchPlayer,
  });

  final NgChooseTracks chooseTracks;
  final NgChooseTracksNow chooseNow;
  final NgLaunchPlayer launch;

  // Track IDs belong to a particular source and authentication session.
  static final _picked = <Record, PrePlaybackTrackChoice>{};

  static void forgetPickedTracks() => _picked.clear();

  static Record _scope(BuildContext context, MediaItem item) => (
    context.read<ActiveProfileProvider?>()?.activeId,
    context.getMediaClientForItemOrNull(item)?.authenticationSessionId,
    item.backend,
    item.globalKey,
  );

  static Record _key(Record scope, MediaItem item, int index) {
    final versions = item.mediaVersions;
    final version = versions != null && index >= 0 && index < versions.length ? versions[index] : null;
    return (scope, index, version?.id, version?.signature);
  }

  static bool _matches(MediaSourceInfo source, PrePlaybackTrackChoice choice) {
    final audio = choice.audio;
    final subtitle = choice.subtitle;
    return (audio == null ||
            audio == AudioTrack.auto ||
            PlaybackSubtitleResolver.audioTracksForSource(source).contains(audio)) &&
        (subtitle == null ||
            subtitle == SubtitleTrack.off ||
            subtitle == SubtitleTrack.auto ||
            source.subtitleTracks.any((s) => PlaybackSubtitleResolver.subtitleTrackForSource(s) == subtitle));
  }

  static Future<int> _version(MediaItem item, int? index) async =>
      index ?? (await resolveSavedMediaVersionFor(item))?.index ?? 0;

  @override
  Future<bool> chooseAudioAndSubtitles(BuildContext context, MediaItem item, {int? mediaIndex}) async {
    final scope = _scope(context, item);
    final index = await _version(item, mediaIndex);
    if (!context.mounted || scope != _scope(context, item)) return false;
    final choice = await chooseNow(context, item, mediaIndex: index);
    // Nothing to choose from (no track rows, offline) comes back as "go ahead" with no tracks.
    if (choice.cancelled || choice.subtitle == null) return false;
    if (!context.mounted || scope != _scope(context, item)) return false;
    _picked[_key(scope, item, index)] = choice;
    if (_picked.length > 128) _picked.remove(_picked.keys.first);
    return true;
  }

  @override
  void play(BuildContext context, NgVersionOption option) => unawaited(_play(context, option));

  /// Every NG Play path (Play, Resume, Start over, episodes) asks for the tracks first when the viewer turned
  /// "Choose tracks before playback" on, as the details screen does; Cancel starts nothing.
  Future<void> _start(BuildContext context, MediaItem item, {int? mediaIndex, bool resolveWatchState = true}) async {
    final scope = _scope(context, item);
    var choice = await chooseTracks(context, item, mediaIndex: mediaIndex);
    if (choice.cancelled || !context.mounted) return;
    // No question asked (the setting is off): the viewer's own pick from the "Audio & subtitles" pill applies.
    if (choice.audio == null && choice.subtitle == null && _picked.isNotEmpty) {
      final index = await _version(item, mediaIndex);
      if (!context.mounted || scope != _scope(context, item)) return;
      final key = _key(scope, item, index);
      final saved = _picked[key];
      if (saved != null) {
        final client = context.getMediaClientForItemOrNull(item);
        if (client == null) {
          choice = saved;
        } else {
          try {
            final resolved = await fetchPlaybackSource(client, item, mediaIndex: index);
            if (resolved.mediaIndex == index && resolved.source != null && _matches(resolved.source!, saved)) {
              choice = saved;
              mediaIndex = index;
            } else {
              _picked.remove(key);
            }
          } catch (_) {
            // No source to validate against. Keep automatic track selection.
          }
        }
      }
    }
    if (!context.mounted || scope != _scope(context, item)) return;
    await launch(
      context,
      metadata: item,
      preferredAudioTrack: choice.audio,
      preferredSubtitleTrack: choice.subtitle,
      selectedMediaIndex: mediaIndex,
      resolveWatchState: resolveWatchState,
    );
  }

  Future<void> _play(BuildContext context, NgVersionOption option) async {
    final versions = option.copy.mediaVersions ?? const [];
    if (versions.length > 1) {
      await saveMediaVersionPreferenceFor(option.copy, index: option.mediaIndex, versions: versions);
      if (!context.mounted) return;
    }
    await _start(context, option.copy, mediaIndex: option.mediaIndex);
  }

  @override
  Future<String?> playbackTracksLine(
    BuildContext context,
    MediaItem item, {
    int? mediaIndex,
    bool short = false,
  }) async {
    try {
      final client = context.getMediaClientForItemOrNull(item);
      if (client == null) return null;
      final fetched = await client.fetchItem(item.id);
      if (fetched == null || !context.mounted) return null;
      final full = fetched.copyWith(
        serverId: item.serverId ?? fetched.serverId,
        serverName: item.serverName ?? fetched.serverName,
      );
      final resolved = await fetchPlaybackSource(client, full, mediaIndex: mediaIndex);
      final source = resolved.source;
      if (source == null || !context.mounted) return null;
      final preview = previewPlaybackTracks(
        full,
        source,
        profile: context.read<AccountPreferencesController?>()?.activePreferences,
        alwaysShowSubtitlesOnDevice:
            SettingsService.instanceOrNull?.read(SettingsService.alwaysShowSubtitlesOnDevice) ?? false,
      );
      if (preview == null) return null;
      String join(String primary, String? secondary) =>
          secondary == null || secondary.isEmpty ? primary : '$primary · $secondary';
      var audio = preview.audio?.label;
      var subtitle = preview.subtitle?.label;
      final picked = _picked[_key(_scope(context, item), item, resolved.mediaIndex ?? mediaIndex ?? 0)];
      if (picked != null && _matches(source, picked)) {
        // The viewer's own pick wins over the ladder (Auto keeps the ladder's audio).
        final audioId = int.tryParse((picked.audio?.id ?? '').replaceFirst('source:', ''));
        final subId = int.tryParse((picked.subtitle?.id ?? '').replaceFirst('source:', ''));
        audio = source.audioTracks.where((x) => x.id == audioId).firstOrNull?.label ?? audio;
        subtitle = subId == null ? null : source.subtitleTracks.where((x) => x.id == subId).firstOrNull?.label;
      }
      final s = t.ng.s3c.detail;
      if (short) {
        return [audio?.primary, subtitle?.primary ?? t.common.off].whereType<String>().join(' · ');
      }
      return [
        if (audio != null) s.audioLine(label: join(audio.primary, audio.secondary)),
        s.subtitlesLine(label: subtitle == null ? t.common.off : join(subtitle.primary, subtitle.secondary)),
      ].join(' · ');
    } catch (_) {
      // best-effort: the line is only a hint.
      return null;
    }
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
  Future<void> shuffleSeason(BuildContext context, MediaItem season) async {
    await MediaListPlaybackLauncher.forItem(context, season).launchShuffledShow(metadata: season);
  }

  @override
  void playEpisode(BuildContext context, MediaItem episode) => unawaited(_start(context, episode));

  @override
  void playFromStart(BuildContext context, MediaItem item, {int? mediaIndex}) =>
      unawaited(_start(context, item.copyWith(viewOffsetMs: 0), mediaIndex: mediaIndex, resolveWatchState: false));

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
  NgExtras? extras(BuildContext context, MediaItem item) => AppExtras.create(context, item);

  @override
  Future<NgGoneOffers> goneOffers(BuildContext context, MediaItem item) async {
    final title = (item.kind == MediaKind.episode ? (item.grandparentTitle ?? item.displayTitle) : item.displayTitle)
        .trim();
    final lookFor = title.isEmpty
        ? null
        : (BuildContext page) {
            // Leave the page (its row refreshes), then the shell opens the search with the title typed in.
            Navigator.of(page).pop(true);
            NgSearchRequest.ask(title);
          };
    return NgGoneOffers(lookFor: lookFor, request: await _requestOffer(context, item, title));
  }

  /// "Request it": the connected Seerr, when the viewer may request this kind and the card still carries a TMDB id.
  /// Keith's own request flow (quick request or season / quality sheet) does the asking.
  Future<void Function(BuildContext)?> _requestOffer(BuildContext context, MediaItem item, String title) async {
    final kind = switch (item.kind) {
      MediaKind.movie => MediaKind.movie,
      MediaKind.show || MediaKind.season || MediaKind.episode => MediaKind.show,
      _ => null,
    };
    if (kind == null) return null;
    try {
      final source = context.read<CatalogSourcesProvider>().seerrSource;
      final tmdb = ExternalIds.fromMediaMetadata(item.raw, item.guid).tmdb;
      if (source == null || tmdb == null || !source.supportsTitleActions(kind)) return null;
      await source.client.intents.load(kind, tmdb);
      final state = source.client.intents.peek(kind, tmdb);
      final action = seerrTitleActions(source, kind, state).firstOrNull;
      if (action == null) return null;
      return (page) => unawaited(
        performSeerrTitleAction(page, source: source, kind: kind, tmdbId: tmdb, title: title, action: action),
      );
    } catch (_) {
      // best-effort: without Seerr (or its answer) the page simply does not offer a request.
      return null;
    }
  }

  /// "Watch with services" (remote streams) and "Links" (where to watch), the same two entries the existing
  /// detail screen adds to its menu; they live in the More panel's Details section.
  List<MediaMenuExtraEntry> _serviceEntries(BuildContext context, MediaItem item, MediaItem? streamItem) {
    final video = item.kind == MediaKind.movie || item.kind == MediaKind.show || item.kind == MediaKind.episode;
    if (!video && item.kind != MediaKind.season) return const [];
    return [
      if (!appleStoreRestricted)
        MediaMenuExtraEntry(
          icon: Symbols.cloud_rounded,
          label: t.streaming.watchWithServices,
          onSelected: () => unawaited(_watchWithServices(context, item, streamItem)),
        ),
      if (ExternalAccessDirectory.forMediaKind(item.kind) == ExternalAccessCategory.video)
        MediaMenuExtraEntry(
          icon: Symbols.open_in_new_rounded,
          label: t.explore.detail.links,
          onSelected: () => unawaited(
            Navigator.of(context).push<void>(
              MaterialPageRoute<void>(
                builder: (_) => ExternalAccessScreen(
                  title: item.displayTitle,
                  tmdbType: switch (item.kind) {
                    MediaKind.movie => 'movie',
                    MediaKind.show => 'tv',
                    _ => null,
                  },
                  tmdbId: ExternalIds.fromMediaMetadata(item.raw, item.guid).tmdb,
                  categories: const [ExternalAccessCategory.video, ExternalAccessCategory.rentals],
                ),
              ),
            ),
          ),
        ),
    ];
  }

  /// Opens the remote stream picker for [streamItem] (the episode or movie to play), as the existing detail
  /// screen does: set-up first when no add-on or account is connected.
  Future<void> _watchWithServices(BuildContext context, MediaItem item, MediaItem? streamItem) async {
    final streaming = context.read<RemoteStreamingProvider>();
    bool connected() => streaming.addons.any((addon) => addon.enabled) || streaming.accounts.isNotEmpty;
    final navigator = Navigator.of(context);
    if (!connected()) {
      await navigator.push<void>(MaterialPageRoute<void>(builder: (_) => const RemoteStreamingSettingsScreen()));
      if (!context.mounted || !connected()) return;
    }
    final playback = item.kind == MediaKind.show || item.kind == MediaKind.season ? streamItem : item;
    if (playback == null) {
      showErrorSnackBar(context, t.streaming.remoteNeedsEpisode);
      return;
    }
    final client = context.getMediaClientForItemOrNull(playback);
    if (client == null) {
      showErrorSnackBar(context, t.cast.serverNotAvailable);
      return;
    }
    try {
      final isEpisode = playback.kind == MediaKind.episode;
      final lookupId = isEpisode ? (playback.grandparentId ?? playback.id) : playback.id;
      final ids = await client.fetchExternalIds(lookupId);
      if (!context.mounted) return;
      final titleId = ids.imdb ?? (ids.tmdb == null ? null : 'tmdb:${ids.tmdb}');
      if (titleId == null || titleId.isEmpty) {
        showErrorSnackBar(context, t.streaming.remoteNeedsExternalId);
        return;
      }
      if (isEpisode && (playback.parentIndex == null || playback.index == null)) {
        showErrorSnackBar(context, t.streaming.remoteNeedsEpisodeNumber);
        return;
      }
      final request = RemoteStreamRequest(
        type: isEpisode ? 'series' : 'movie',
        id: isEpisode ? '$titleId:${playback.parentIndex}:${playback.index}' : titleId,
        title: isEpisode
            ? playback.grandparentTitle ?? playback.parentTitle ?? item.title ?? ''
            : playback.title ?? item.title ?? '',
        year: playback.year,
        season: isEpisode ? playback.parentIndex : null,
        episode: isEpisode ? playback.index : null,
      );
      await navigator.push<void>(
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: 'remote-stream-picker'),
          builder: (_) => RemoteStreamPickerScreen(
            request: request,
            identifiers: {
              if (ids.imdb != null) 'imdb': ids.imdb!,
              if (ids.tmdb != null) 'tmdb': '${ids.tmdb}',
              if (ids.tvdb != null) 'tvdb': '${ids.tvdb}',
            },
            durationMs: playback.durationMs,
            playbackItem: playback,
          ),
        ),
      );
    } catch (_) {
      if (context.mounted) showErrorSnackBar(context, t.streaming.streamLookupFailed);
    }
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
  Future<void> openSeason(BuildContext context, NgDetailController show) async {
    await Navigator.of(context).push<bool>(ngSeasonRouteFor(show, this));
  }

  @override
  Future<bool> openEpisode(BuildContext context, MediaItem episode) async =>
      await Navigator.of(context).push<bool>(ngEpisodeRoute(episode, actions: this)) ?? false;

  @override
  void showMenu(BuildContext focusContext) =>
      focusContext.findAncestorStateOfType<MediaContextMenuState>()?.showContextMenu(focusContext);

  @override
  Future<bool> playVersionAndQuality(BuildContext context, NgVersionOption option) =>
      promptAndPlayVersion(context, option.copy, presetVersionIndex: option.mediaIndex);

  @override
  Widget decorate(
    BuildContext context,
    MediaItem item,
    Widget child, {
    VoidCallback? onPlayTrailer,
    NgMoreInfo? more,
    NgExtras? extras,
    MediaItem? streamItem,
  }) => MediaContextMenu(
    item: item,
    onPlayTrailer: onPlayTrailer,
    extraEntries: [
      // Always first, so its menu value is NgMoreInfo.episodeDetailsValue.
      if (more?.onEpisodeDetails != null)
        MediaMenuExtraEntry(
          icon: Symbols.info_rounded,
          label: t.ng.s3c.detail.moreEpisodeDetails,
          onSelected: more!.onEpisodeDetails!,
        ),
      if (extras != null && extras.previews.isNotEmpty)
        MediaMenuExtraEntry(
          icon: Symbols.theaters_rounded,
          label: t.bonusExtras.seeAll,
          onSelected: () => extras.browse(context),
        ),
      ..._serviceEntries(context, item, streamItem),
    ],
    presenter: more == null
        ? null
        : (context, _, choices) async {
            final picked = await showNgMorePanel(context, title: item.displayTitle, info: more, choices: choices);
            // Several copies: Version & Quality asks which copy first (his flow only knows the one item's versions).
            if (picked == 'play_version' && more.versionPicks.length > 1 && context.mounted) {
              final option = await showNgVersionPicker(context, picks: more.versionPicks);
              if (option != null && context.mounted) await playVersionAndQuality(context, option);
              return null;
            }
            return picked;
          },
    child: child,
  );
}
