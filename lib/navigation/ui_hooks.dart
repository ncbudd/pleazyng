import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/widgets.dart';

import '../media/media_backend.dart';
import '../media/media_item.dart';
import '../media/media_playlist.dart';
import '../theme/mono_theme.dart';
import '../utils/platform_detector.dart';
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
  });

  final bool isOfflineMode;
  final bool initialPromptHandled;
  final bool initialSourceLibrary;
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

/// Builds the screen of the settings route; null keeps `SettingsScreen`.
typedef SettingsScreenBuilder = Widget? Function(BuildContext context, {Key? key});

/// The palette the app paints with instead of [chosen], the one the stored
/// theme resolves to (null for System).
typedef PaletteOverride = MonoPalette? Function(MonoPalette? chosen);

/// One way to sign in on the TV sign-in screen.
@immutable
class TvAuthChoice {
  const TvAuthChoice({
    required this.label,
    required this.onPressed,
    this.badge,
    this.primary = false,
    this.quiet = false,
  });

  final String label;

  /// Null while busy.
  final VoidCallback? onPressed;

  /// The service's mark (Plex, Jellyfin, Emby), if any.
  final Widget? badge;

  /// The first way to sign in; gets focus first.
  final bool primary;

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
  /// Used only where the TV home layout applies ([PlatformDetector.usesTvHomeLayout]).
  static TvShellBuilder? tvShell;
  static DetailRouteBuilder? detailRoute;
  static PersonRouteBuilder? personRoute;
  static CollectionRouteBuilder? collectionRoute;
  static PlaylistRouteBuilder? playlistRoute;
  static PlayerControlsBuilder? playerControls;
  static PlayNextPromptBuilder? playNextPrompt;
  static SettingsScreenBuilder? settingsScreen;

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

  /// Wraps the whole app (debug overlays of a front end).
  static AppWrapper? appWrapper;

  /// Extra observers on the root navigator.
  static List<NavigatorObserver> navigatorObservers = <NavigatorObserver>[];

  static Widget wrapApp(BuildContext context, Widget child) => appWrapper?.call(context, child) ?? child;

  static Widget? buildTvShell(BuildContext context, TvShellRequest request) {
    final builder = tvShell;
    if (builder == null || !PlatformDetector.usesTvHomeLayout()) return null;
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
    personRoute = null;
    collectionRoute = null;
    playlistRoute = null;
    playerControls = null;
    playNextPrompt = null;
    settingsScreen = null;
    palette = null;
    appWrapper = null;
    tvAuthFrame = null;
    tvAuthChoices = null;
    plexPinWait = null;
    pinEntry = null;
    tvScreens = null;
    tvSettings = null;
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
