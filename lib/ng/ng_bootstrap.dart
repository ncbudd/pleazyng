import 'package:flutter/foundation.dart';

import '../navigation/ui_hooks.dart';
import '../services/bundled_fonts.dart';
import '../utils/app_logger.dart';
import '../utils/platform_detector.dart';

/// Compile-time switch for our own debugging: `--dart-define=NG_TV_UI=false` skips [ngBootstrap] entirely.
/// Never a setting, and never off in a build handed to anyone.
const bool ngTvUiEnabled = bool.fromEnvironment('NG_TV_UI', defaultValue: true);

/// The builders the new TV UI puts into [UiHooks]. A null builder leaves that seam on the existing screen.
@immutable
class NgHookSet {
  const NgHookSet({this.tvShell, this.detailRoute, this.playerControls, this.settingsScreen});

  /// Nothing installed: every seam keeps the existing screen.
  static const NgHookSet none = NgHookSet();

  final TvShellBuilder? tvShell;
  final DetailRouteBuilder? detailRoute;
  final PlayerControlsBuilder? playerControls;
  final SettingsScreenBuilder? settingsScreen;

  bool get isEmpty => tvShell == null && detailRoute == null && playerControls == null && settingsScreen == null;
}

/// The hooks each build phase has made live. Phases add their builder here as they ship (R1 the shell,
/// R3 the detail route, R4 the player controls, R6 settings). Empty until then.
const NgHookSet ngShippedHooks = NgHookSet.none;

/// Starts the new TV UI: on a TV device (and only there) registers the UI font and installs [hooks] into
/// [UiHooks]. Returns whether it installed anything. Call once, after `TvDetectionService` has resolved.
///
/// Not called from `main.dart` yet; while nothing calls it, or while [hooks] is empty, the app runs exactly
/// as it does without the new UI.
Future<bool> ngBootstrap({NgHookSet hooks = ngShippedHooks}) async {
  if (!ngTvUiEnabled || !PlatformDetector.usesTvHomeLayout() || hooks.isEmpty) return false;
  installNgHooks(hooks);
  try {
    await BundledFonts.registerUiFont();
  } catch (error, stackTrace) {
    // The platform font keeps painting; the UI itself still works.
    appLogger.w('TV UI font could not be registered', error: error, stackTrace: stackTrace);
  }
  return true;
}

/// Puts [hooks] into [UiHooks], replacing whatever was there. Tests use this directly.
void installNgHooks(NgHookSet hooks) {
  UiHooks.tvShell = hooks.tvShell;
  UiHooks.detailRoute = hooks.detailRoute;
  UiHooks.playerControls = hooks.playerControls;
  UiHooks.settingsScreen = hooks.settingsScreen;
}
