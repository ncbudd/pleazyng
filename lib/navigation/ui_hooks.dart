import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/widgets.dart';

import '../media/media_backend.dart';
import '../media/media_item.dart';
import '../media/media_server_client.dart';
import '../media/media_playlist.dart';
import '../models/livetv_channel.dart';
import '../models/livetv_program.dart';
import '../theme/mono_theme.dart';
import '../utils/platform_detector.dart';
import 'navigation_tabs.dart';
import 'tv_screen_hooks.dart';

export 'tv_screen_hooks.dart';

/// What the profile navigator would hand `MainScreen`; a replacement shell
/// gets the same.
@immutable
class TvShellRequest {
  const TvShellRequest({
    required this.isOfflineMode,
    required this.initialPromptHandled,
    required this.initialSourceLibrary,
    this.initialTab,
  });

  final bool isOfflineMode;
  final bool initialPromptHandled;
  final bool initialSourceLibrary;
  final NavigationTabId? initialTab;
}

/// The arguments of `mediaDetailRoute`.
@immutable
class DetailRouteRequest {
  const DetailRouteRequest({
    required this.metadata,
    this.isOffline = false,
    this.initialSeasonIndex,
    this.initialSeasonId,
    this.initialEpisodeId,
  });

  final MediaItem metadata;
  final bool isOffline;
  final int? initialSeasonIndex;
  final String? initialSeasonId;
  final String? initialEpisodeId;
}

/// The arguments of `navigateToPersonMedia`: the person whose titles the page lists, on the server that knows them.
@immutable
class PersonRouteRequest {
  const PersonRouteRequest({
    required this.personId,
    required this.name,
    this.thumbPath,
    this.characterName,
    required this.serverId,
    this.serverName,
    required this.backend,
  });

  final String personId;
  final String name;
  final String? thumbPath;
  final String? characterName;
  final String serverId;
  final String? serverName;
  final MediaBackend backend;
}

/// Builds the profile shell; null keeps the default one.
typedef TvShellBuilder = Widget? Function(BuildContext context, TvShellRequest request);

/// Builds the detail route for an item; null keeps the default one.
typedef DetailRouteBuilder = PageRoute<bool>? Function(DetailRouteRequest request);

/// Builds the person (cast member) route; null keeps the default one.
typedef PersonRouteBuilder = PageRoute<void>? Function(PersonRouteRequest request);

/// Builds the page for a server collection or a playlist; null keeps the existing screen. The route completes with
/// whether the list changed (a deleted collection) so the list behind it can refresh.
typedef CollectionRouteBuilder = PageRoute<bool>? Function(MediaItem collection);
typedef PlaylistRouteBuilder = PageRoute<bool>? Function(MediaPlaylist playlist);

/// The music pages a front end may draw itself. Each builder returns null to keep the existing screen; a front end
/// that wants the existing screen on purpose ("Classic view") pushes it directly.
@immutable
class MusicScreenHooks {
  const MusicScreenHooks({this.home, this.album, this.artist, this.nowPlaying});

  /// The Music home page.
  final Widget? Function(BuildContext context)? home;

  /// An album's page; [isOffline] reads the tracks from downloads.
  final Widget? Function(BuildContext context, MediaItem album, bool isOffline)? album;

  /// An artist's page.
  final Widget? Function(BuildContext context, MediaItem artist)? artist;

  /// The full-screen player (Keith's session stays the source of truth).
  final Widget? Function(BuildContext context)? nowPlaying;
}

/// What Keith's Live TV programme sheet is given when it opens: the airing, its channel, and one callback per
/// action that applies (Keith decides which; a null callback means the action is not offered). A front end draws
/// them however it likes; every callback is Keith's own call, so recording, series rules and the confirms stay his.
@immutable
class ProgramSheetRequest {
  const ProgramSheetRequest({
    required this.program,
    required this.channel,
    required this.posterUrl,
    required this.onTuneChannel,
    this.onCatchupProgram,
    this.onDispatcharrRecordProgram,
    this.onLocalIptvRecordProgram,
    this.onLocalSeries,
    this.client,
    this.onRecordingStateChanged,
  });

  final LiveTvProgram program;
  final LiveTvChannel? channel;

  /// The poster, already resolved for an 80 x 120 slot.
  final String? posterUrl;
  final VoidCallback? onTuneChannel;
  final VoidCallback? onCatchupProgram;
  final Future<bool> Function()? onDispatcharrRecordProgram;
  final Future<bool> Function()? onLocalIptvRecordProgram;
  final Future<bool> Function()? onLocalSeries;

  /// The DVR client of the programme's server; recording through it is Keith's `recordProgram`.
  final MediaServerClient? client;
  final ValueChanged<bool>? onRecordingStateChanged;
}

/// Shows the programme sheet itself and returns true, or returns false to keep Keith's sheet.
typedef ProgramSheetPresenter = bool Function(BuildContext context, ProgramSheetRequest request);

/// Builds the player controls. [defaultControls] is the `PlexVideoControls`
/// the player screen configured, whose fields are the whole controls
/// contract; null keeps it.
typedef PlayerControlsBuilder = Widget? Function(BuildContext context, Widget defaultControls);

/// What the player's Play next prompt shows and does. The screen keeps the countdown, the timer, the focus rules
/// and the Cancel / Play next decisions; a front end only draws the card.
class PlayNextPromptRequest {
  const PlayNextPromptRequest({
    required this.nextEpisode,
    required this.countdown,
    required this.totalSeconds,
    required this.playFocusNode,
    required this.cancelFocusNode,
    required this.onCancel,
    required this.onPlayNext,
  });

  final MediaItem nextEpisode;

  /// Seconds left; zero or below means no countdown is running (auto-play is off).
  final ValueListenable<int> countdown;

  /// The configured countdown length (Settings > Playback > Play next countdown).
  final int totalSeconds;
  final FocusNode playFocusNode;
  final FocusNode cancelFocusNode;
  final VoidCallback onCancel;
  final VoidCallback onPlayNext;
}

/// Draws the Play next prompt card (bottom right of the player); null keeps the app's own card.
typedef PlayNextPromptBuilder = Widget? Function(BuildContext context, PlayNextPromptRequest request);

/// What the player's Still watching prompt shows and does. The screen keeps the 30 s countdown, its timer, the
/// focus rules and what Pause and Continue do; a front end only draws the card.
class StillWatchingPromptRequest {
  const StillWatchingPromptRequest({
    required this.countdown,
    required this.totalSeconds,
    required this.pauseFocusNode,
    required this.continueFocusNode,
    required this.onPause,
    required this.onContinue,
  });

  /// Seconds left before playback pauses.
  final ValueListenable<int> countdown;

  /// Where the countdown starts.
  final int totalSeconds;
  final FocusNode pauseFocusNode;
  final FocusNode continueFocusNode;
  final VoidCallback onPause;
  final VoidCallback onContinue;
}

/// Draws the Still watching card; null keeps the app's own card.
typedef StillWatchingPromptBuilder = Widget? Function(BuildContext context, StillWatchingPromptRequest request);

/// What the "episode N is missing" dialog of the player offers. The player decides what is shown and what each
/// choice does; the dialog closes with the chosen episode ([onPlayCopy], [onPlayLater]) or with nothing
/// ([onCancel]). [copy] resolves to the same episode on another server, or null when there is none.
class MissingEpisodeDialogRequest {
  const MissingEpisodeDialogRequest({
    required this.missing,
    required this.next,
    required this.copy,
    required this.onCancel,
    required this.onPlayCopy,
    required this.onPlayLater,
  });

  /// The episode number that is not in the sequence.
  final int missing;

  /// The episode that follows the gap (what "play anyway" plays).
  final MediaItem next;
  final Future<MediaItem?> copy;
  final VoidCallback onCancel;
  final ValueChanged<MediaItem> onPlayCopy;
  final VoidCallback onPlayLater;
}

/// Draws the missing-episode dialog inside the player's dialog route; null keeps the app's own dialog.
typedef MissingEpisodeDialogBuilder = Widget? Function(BuildContext context, MissingEpisodeDialogRequest request);

/// One audio track or subtitle of the pre-play track dialog.
@immutable
class PrePlayTrackOption {
  const PrePlayTrackOption({required this.label});

  final String label;
}

/// What the dialog that asks for tracks before playback (Settings > Playback > Choose tracks before playback)
/// shows and does. The details page builds the option lists (the first audio option is the automatic choice, the
/// first subtitle option is Off) and the starting choice; [onPlay] takes the chosen indexes into those lists and
/// closes the dialog with the result, [onCancel] closes it with none.
class PrePlayTracksRequest {
  const PrePlayTracksRequest({
    required this.title,
    required this.audio,
    required this.subtitles,
    required this.initialAudio,
    required this.initialSubtitle,
    required this.onCancel,
    required this.onPlay,
    this.chooseOnly = false,
  });

  /// True when the dialog only sets the pick (the detail pages' Audio & subtitles): the confirm button reads
  /// Done and [onPlay] still hands back the choice, but nothing starts.
  final bool chooseOnly;

  /// The item that is about to play.
  final String title;
  final List<PrePlayTrackOption> audio;
  final List<PrePlayTrackOption> subtitles;
  final int initialAudio;
  final int initialSubtitle;
  final VoidCallback onCancel;
  final void Function(int audio, int subtitle) onPlay;
}

/// Draws the pre-play track dialog inside the details page's dialog route; null keeps the app's own dialog.
typedef PrePlayTracksBuilder = Widget? Function(BuildContext context, PrePlayTracksRequest request);

/// Builds the screen of the settings route; null keeps `SettingsScreen`.
typedef SettingsScreenBuilder = Widget? Function(BuildContext context, {Key? key});

/// The palette the app paints with instead of [chosen], the one the stored
/// theme resolves to (null for System).
typedef PaletteOverride = MonoPalette? Function(MonoPalette? chosen);

/// Non-server destinations have no backend badge. Never infer them from a translated label.
enum TvAuthDestination { files, music, podcasts, liveTv, games, capabilities }

/// One way to sign in on the TV sign-in screen.
@immutable
class TvAuthChoice {
  const TvAuthChoice({
    required this.label,
    required this.onPressed,
    this.badge,
    this.primary = false,
    this.quiet = false,
    this.destination,
  });

  final String label;

  /// Null while busy.
  final VoidCallback? onPressed;

  /// The service's mark (Plex, Jellyfin, Emby), if any.
  final Widget? badge;

  /// The first way to sign in; gets focus first.
  final bool primary;

  final TvAuthDestination? destination;

  /// A minor link (privacy policy), drawn smaller.
  final bool quiet;
}

/// The ways to sign in, with the error to show under them (if any).
typedef TvAuthChoicesBuilder = Widget? Function(BuildContext context, List<TvAuthChoice> choices, String? error);

/// The whole TV sign-in page around [body] (the choices, the Plex wait, or the progress state).
typedef TvAuthFrameBuilder = Widget? Function(BuildContext context, Widget body);

/// What the Plex PIN wait shows on TV.
@immutable
class PlexPinWaitRequest {
  const PlexPinWaitRequest({
    required this.code,
    required this.authUrl,
    required this.onRetry,
    required this.onCancel,
    this.error,
    this.expiresAt,
  });

  /// The code a person types at plex.tv/link (4 characters on TV).
  final String code;

  /// The auth web app URL for the QR code.
  final String authUrl;
  final VoidCallback onRetry;
  final VoidCallback onCancel;
  final String? error;

  /// When the code runs out (null when unknown).
  final DateTime? expiresAt;

  /// No code yet: the page waits for one.
  bool get gettingCode => code.isEmpty && error == null;
}

typedef PlexPinWaitBuilder = Widget? Function(BuildContext context, PlexPinWaitRequest request);

/// Asks for a profile or parental PIN; resolves to the digits, or null when cancelled. [errorMessage] follows a
/// wrong PIN. Returning null from the builder itself keeps the existing dialog.
typedef PinEntryBuilder = Future<String?>? Function(BuildContext context, String userName, String? errorMessage);

/// Wraps the app's root (inside `MaterialApp.builder`); null keeps it as is.
typedef AppWrapper = Widget Function(BuildContext context, Widget child);

/// Optional replacements for a few app-wide choke points: the profile shell,
/// the media detail route, the player controls, the settings screen and the
/// palette.
///
/// Every builder is null by default, and then each choke point builds exactly
/// what it built before. A different front end for a device class can set
/// them once at startup instead of branching inside the screens. Nothing in
/// the app sets them, and tests never do unless they test a hook.
abstract final class UiHooks {
  /// Shared by remote and desktop layouts. Touch devices keep their own navigation.
  static TvShellBuilder? tvShell;
  static DetailRouteBuilder? detailRoute;

  /// Desktop shares title pages with TV without replacing native settings, dialogs or sign-in.
  static Widget? Function(BuildContext, TvCatalogDetailRequest)? catalogDetail;
  static PersonRouteBuilder? personRoute;
  static CollectionRouteBuilder? collectionRoute;
  static PlaylistRouteBuilder? playlistRoute;
  static PlayerControlsBuilder? playerControls;
  static PlayNextPromptBuilder? playNextPrompt;
  static StillWatchingPromptBuilder? stillWatchingPrompt;
  static MissingEpisodeDialogBuilder? missingEpisodeDialog;
  static PrePlayTracksBuilder? prePlayTracks;
  static SettingsScreenBuilder? settingsScreen;

  /// The Live TV programme sheet.
  static ProgramSheetPresenter? programSheet;

  /// Replaces the palette the stored theme resolves to, so a front end can keep
  /// one look on every screen it hosts.
  static PaletteOverride? palette;

  /// The TV sign-in screen: its page, its list of choices, and the Plex PIN wait.
  static TvAuthFrameBuilder? tvAuthFrame;
  static TvAuthChoicesBuilder? tvAuthChoices;
  static PlexPinWaitBuilder? plexPinWait;
  static PinEntryBuilder? pinEntry;

  /// Whole-screen replacements on TV (sign-in, servers, profiles and more); see [TvScreenHooks].
  static TvScreenHooks? tvScreens;

  /// Settings widgets drawn as S3 rows inside the TV settings pane; see [TvSettingsHooks].
  static TvSettingsHooks? tvSettings;

  /// Music pages (home, album, artist) on TV; see [MusicScreenHooks].
  static MusicScreenHooks? musicScreens;

  /// Set by a shell that shows Music as a rail destination: selects it and returns true. [openMusicHome] uses it
  /// before pushing a page of its own.
  static bool Function()? openMusicDestination;

  /// Wraps the whole app (debug overlays of a front end).
  static AppWrapper? appWrapper;

  /// Extra observers on the root navigator.
  static List<NavigatorObserver> navigatorObservers = <NavigatorObserver>[];

  static Widget wrapApp(BuildContext context, Widget child) => appWrapper?.call(context, child) ?? child;

  static Widget? buildTvShell(BuildContext context, TvShellRequest request) {
    final builder = tvShell;
    if (builder == null || !(PlatformDetector.usesTvHomeLayout() || PlatformDetector.isDesktopOS())) return null;
    return builder(context, request);
  }

  static PageRoute<bool>? buildDetailRoute(DetailRouteRequest request) => detailRoute?.call(request);

  static PageRoute<void>? buildPersonRoute(PersonRouteRequest request) => personRoute?.call(request);

  static PageRoute<bool>? buildCollectionRoute(MediaItem collection) => collectionRoute?.call(collection);

  static PageRoute<bool>? buildPlaylistRoute(MediaPlaylist playlist) => playlistRoute?.call(playlist);

  static Widget? buildSettingsScreen(BuildContext context, {Key? key}) => settingsScreen?.call(context, key: key);

  static MonoPalette? resolvePalette(MonoPalette? chosen) {
    final override = palette;
    return override == null ? chosen : override(chosen);
  }

  /// Clears every hook.
  static void reset() {
    tvShell = null;
    detailRoute = null;
    catalogDetail = null;
    personRoute = null;
    collectionRoute = null;
    playlistRoute = null;
    playerControls = null;
    playNextPrompt = null;
    stillWatchingPrompt = null;
    missingEpisodeDialog = null;
    prePlayTracks = null;
    programSheet = null;
    settingsScreen = null;
    palette = null;
    appWrapper = null;
    tvAuthFrame = null;
    tvAuthChoices = null;
    plexPinWait = null;
    pinEntry = null;
    tvScreens = null;
    tvSettings = null;
    musicScreens = null;
    navigatorObservers = <NavigatorObserver>[];
  }
}

/// A [Builder] for the player controls that lets [UiHooks.playerControls]
/// replace them. With no hook it builds what [builder] returns, as [Builder]
/// would.
class PlayerControlsSeam extends StatelessWidget {
  const PlayerControlsSeam({super.key, required this.builder});

  final WidgetBuilder builder;

  @override
  Widget build(BuildContext context) {
    final controls = builder(context);
    return UiHooks.playerControls?.call(context, controls) ?? controls;
  }
}
