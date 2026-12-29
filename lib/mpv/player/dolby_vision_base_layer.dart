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
  // Both paired desktop engines expose this option. It stops demux pairing
  // before opening a dependent stream. A stock engine still has vf=format.
  final paired = (Platform.isLinux || Platform.isWindows) && await player.getProperty('dv-base-layer-only') != null;
  const label = '@pleazy-dv-base';
  final filter = paired ? '$label:format=dolbyvision=no:enhancement-layer=no' : '$label:format=dolbyvision=no';
  Future<void> applyFilter(bool enable) => player.command(enable ? ['vf', 'add', filter] : ['vf', 'remove', label]);
  bool windowsChanged = false;
  bool pairingChanged = false;
  try {
    if (Platform.isWindows) {
      await player.setProperty('pleazyng-dv-base-layer-only', baseLayerOnly ? 'yes' : 'no');
      windowsChanged = true;
    }
    if (paired) {
      await player.setProperty('dv-base-layer-only', baseLayerOnly ? 'yes' : 'no');
      pairingChanged = true;
    }
    await applyFilter(baseLayerOnly);
  } catch (_) {
    // Roll back independent state even if one of the restore calls fails.
    if (pairingChanged) {
      try {
        await player.setProperty('dv-base-layer-only', wasActive ? 'yes' : 'no');
      } catch (_) {}
      try {
        await applyFilter(wasActive);
      } catch (_) {}
    }
    if (windowsChanged) {
      try {
        await player.setProperty('pleazyng-dv-base-layer-only', wasActive ? 'yes' : 'no');
      } catch (_) {}
    }
    rethrow;
  }
}
