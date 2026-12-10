import 'package:flutter/widgets.dart';

import '../media/media_item.dart';
import '../theme/mono_theme.dart';
import '../utils/platform_detector.dart';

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

/// Builds the profile shell; null keeps the default one.
typedef TvShellBuilder = Widget? Function(BuildContext context, TvShellRequest request);

/// Builds the detail route for an item; null keeps the default one.
typedef DetailRouteBuilder = PageRoute<bool>? Function(DetailRouteRequest request);

/// Builds the player controls. [defaultControls] is the `PlexVideoControls`
/// the player screen configured, whose fields are the whole controls
/// contract; null keeps it.
typedef PlayerControlsBuilder = Widget? Function(BuildContext context, Widget defaultControls);

/// Builds the screen of the settings route; null keeps `SettingsScreen`.
typedef SettingsScreenBuilder = Widget? Function(BuildContext context);

/// The palette the app paints with instead of [chosen], the one the stored
/// theme resolves to (null for System).
typedef PaletteOverride = MonoPalette? Function(MonoPalette? chosen);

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
  static PlayerControlsBuilder? playerControls;
  static SettingsScreenBuilder? settingsScreen;

  /// Replaces the palette the stored theme resolves to, so a front end can keep
  /// one look on every screen it hosts.
  static PaletteOverride? palette;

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

  static Widget? buildSettingsScreen(BuildContext context) => settingsScreen?.call(context);

  static MonoPalette? resolvePalette(MonoPalette? chosen) {
    final override = palette;
    return override == null ? chosen : override(chosen);
  }

  /// Clears every hook.
  static void reset() {
    tvShell = null;
    detailRoute = null;
    playerControls = null;
    settingsScreen = null;
    palette = null;
    appWrapper = null;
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
