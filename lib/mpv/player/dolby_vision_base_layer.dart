import 'dart:io';

import '../../utils/platform_detector.dart';
import 'player.dart';
import 'player_native.dart';

/// The caller owns the per-player latch and clears it before a different
/// source. Never mark the layer selected if either native operation fails.
Future<void> setNativeDolbyVisionBaseLayer(Player player, bool baseLayerOnly, {required bool wasActive}) async {
  if (Platform.isAndroid || PlatformDetector.isAppleTV()) {
    await player.setProperty('dolby-vision-output', baseLayerOnly ? 'no' : 'yes');
    return;
  }
  if (player is! PlayerNative || wasActive == baseLayerOnly) return;
  if (Platform.isWindows) {
    await player.setProperty('pleazyng-dv-base-layer-only', baseLayerOnly ? 'yes' : 'no');
  }
  // Packaged Linux mpv also disables EL pairing. A compatible stock core
  // may still expose mpv's format filter without the Pleazyng option.
  final hasLinuxBaseLayerFlag = Platform.isLinux && await player.getProperty('dv-base-layer-only') != null;
  try {
    if (hasLinuxBaseLayerFlag) {
      await player.setProperty('dv-base-layer-only', baseLayerOnly ? 'yes' : 'no');
    }
    await player.command(
      baseLayerOnly ? ['vf', 'add', '@pleazy-dv-base:format=dolbyvision=no'] : ['vf', 'remove', '@pleazy-dv-base'],
    );
  } catch (_) {
    if (Platform.isWindows) {
      await player.setProperty('pleazyng-dv-base-layer-only', wasActive ? 'yes' : 'no');
    }
    if (hasLinuxBaseLayerFlag) {
      try {
        await player.setProperty('dv-base-layer-only', wasActive ? 'yes' : 'no');
        await player.command(
          wasActive ? ['vf', 'add', '@pleazy-dv-base:format=dolbyvision=no'] : ['vf', 'remove', '@pleazy-dv-base'],
        );
      } catch (_) {}
    }
    rethrow;
  }
}
