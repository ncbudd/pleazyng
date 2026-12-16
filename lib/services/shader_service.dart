import 'dart:io';

import 'package:flutter/foundation.dart';

import '../models/shader_preset.dart';
import '../mpv/mpv_path_list.dart';
import '../mpv/player/player.dart';
import '../utils/app_logger.dart';
import 'ambient_lighting_service.dart';
import 'shader_asset_loader.dart';

/// Applies MPV GLSL presets and the Android ExoPlayer Lanczos GL resampler.
///
/// Handles shader chain building, HDR detection, and runtime switching.
/// When ambient lighting is active, its shader remains last in the chain after
/// any upscaling/processing shaders.
class ShaderService {
  final Player _player;

  /// The preset in mpv's chain. Differs from [_requestedPreset] only while
  /// NVScaler is auto-skipped on HDR content.
  ShaderPreset _currentPreset = ShaderPreset.none;

  /// The preset the caller last asked for; what [reapplyForContent]
  /// re-decides against the picture mpv actually presents.
  ShaderPreset _requestedPreset = ShaderPreset.none;

  /// Reference to ambient lighting service so its shader can stay in an atomic chain update.
  AmbientLightingService? ambientLightingService;

  ShaderService(this._player, {this.tvDetail = false});
  final bool tvDetail;
  bool _detailActive = false;
  int _revision = 0;

  /// The preset applied to the chain — none while NVScaler is auto-skipped.
  ShaderPreset get currentPreset => _currentPreset;

  /// Overrides the platform shader-support detection in host tests.
  @visibleForTesting
  static bool? debugPlatformSupported;

  /// MPV builds include GLSL rendering on every platform, including the
  /// AVFoundation libplacebo/MoltenVK stage. Android ExoPlayer separately
  /// supports the Media3 Lanczos resampler.
  static bool get isPlatformSupported => debugPlatformSupported ?? true;

  /// Whether this player has any video-processing controls.
  bool get isSupported => supportsCustomPresets || (Platform.isAndroid && _player.playerType == 'exoplayer');

  /// Custom GLSL imports remain an MPV-only feature.
  bool get supportsCustomPresets => _player.playerType == 'mpv' && isPlatformSupported;

  /// Filter the shared preset catalog to the actual renderer contract.
  bool supportsPreset(ShaderPreset preset) {
    if (preset.type == ShaderPresetType.none) return true;
    if (_player.playerType == 'exoplayer') {
      return Platform.isAndroid && preset.type == ShaderPresetType.lanczos;
    }
    return supportsCustomPresets && preset.type != ShaderPresetType.lanczos;
  }

  /// Apply a shader preset to the video player.
  ///
  /// For NVScaler with auto-HDR skip enabled, will check video colorspace
  /// and skip shader application for HDR content. That check reads the
  /// decoded picture, so a call before the item's first frame (the start
  /// flow, an in-place swap) decides on stale or absent params;
  /// [reapplyForContent] settles it once a frame exists.
  Future<void> applyPreset(ShaderPreset preset) async {
    if (!supportsPreset(preset)) {
      appLogger.d('ShaderService: ${preset.type.name} is not supported on ${_player.playerType}');
      return;
    }

    _revision++;
    _detailActive = false;
    _requestedPreset = preset;
    try {
      if (_player.playerType == 'exoplayer') {
        await _player.setProperty('exo-video-upscaling', preset.type == ShaderPresetType.lanczos ? 'yes' : 'no');
        _currentPreset = preset;
        return;
      }
      if (_skipsOnHdr(preset) && await _isHdrContent()) {
        appLogger.d('ShaderService: Skipping NVScaler on HDR content');
        await _applyChain(ShaderPreset.none);
        return;
      }
      await _applyChain(preset);
    } catch (e, st) {
      appLogger.w('ShaderService: Failed to apply preset', error: e, stackTrace: st);
      // Don't rethrow - shader failure shouldn't stop playback
    }
  }

  static bool _hd(int? w, int? h) => w != null && h != null && w >= 1280 && w <= 1920 && h >= 540 && h <= 1080;

  Future<bool> _eligibleDetail() async {
    if (_player.playerType == 'exoplayer') {
      final stats = await _player.getStats();
      return stats['sourceIsHdr'] == false &&
          stats['videoMimeType'] != 'video/dolby-vision' &&
          _hd(stats['videoWidth'] as int?, stats['videoHeight'] as int?);
    }
    Future<String> read(String key) async => (await _player.getProperty(key)) ?? '';
    if (!_hd(int.tryParse(await read('width')), int.tryParse(await read('height')))) return false;
    return const {'bt.1886', 'bt.709', 'srgb', 'gamma2.2', 'gamma2.4'}.contains(await read('video-params/gamma')) &&
        await read('video-params/primaries') == 'bt.709' &&
        (int.tryParse(await read('current-tracks/video/dolby-vision-profile')) ?? 0) == 0;
  }

  Future<bool> _refreshDetail() async {
    final revision = _revision;
    var enable = false;
    try {
      enable = ambientLightingService?.isEnabled != true && await _eligibleDetail();
    } catch (_) {
      // Unknown format or a player being torn down. Drop any previous filter.
    }
    if (revision != _revision || enable == _detailActive) return false;
    if (_player.playerType == 'exoplayer') {
      await _player.setProperty('exo-video-upscaling', enable ? 'yes' : 'no');
    } else {
      final detail = enable ? await ShaderAssetLoader.tvDetailShader() : null;
      if (revision != _revision) return false;
      await _applyChain(ShaderPreset.none, detail: detail);
    }
    _detailActive = enable;
    return true;
  }

  /// Re-decide the requested preset against the picture now decoded. Only
  /// an HDR-skipping NVScaler request depends on the content; anything else
  /// is a no-op. Returns whether the applied preset changed.
  Future<bool> reapplyForContent() async {
    final requested = _requestedPreset;
    if (tvDetail && isSupported && !requested.isEnabled) return _refreshDetail();
    if (!supportsPreset(requested) || !_skipsOnHdr(requested)) return false;

    try {
      final target = await _isHdrContent() ? ShaderPreset.none : requested;
      if (target == _currentPreset) return false;
      appLogger.d(
        target.isEnabled
            ? 'ShaderService: Applying ${requested.name}, content is SDR'
            : 'ShaderService: Skipping ${requested.name} on HDR content',
      );
      await _applyChain(target);
      return true;
    } catch (e, st) {
      appLogger.w('ShaderService: Failed to re-apply preset for content', error: e, stackTrace: st);
      return false;
    }
  }

  static bool _skipsOnHdr(ShaderPreset preset) =>
      preset.type == ShaderPresetType.nvscaler && preset.nvscalerConfig?.autoHdrSkip == true;

  /// Replace mpv's chain for [preset] in one operation. This keeps renderer
  /// requirements such as Android's GPU output active while presets change.
  Future<void> _applyChain(ShaderPreset preset, {String? detail}) async {
    final shaderPaths = detail != null ? [detail] : await ShaderAssetLoader.getShadersForPreset(preset);
    final ambientShader = ambientLightingService?.shaderPathForRebuild;
    final shaderChain = [...shaderPaths, ?ambientShader];

    if (shaderChain.isEmpty) {
      await _clearShaders();
    } else {
      final separator = Platform.isWindows ? ';' : ':';
      await _player.command([
        'change-list',
        'glsl-shaders',
        'set',
        MpvPathList.encode(shaderChain, separator: separator),
      ]);
    }
    _currentPreset = preset;

    if (shaderPaths.isNotEmpty) {
      appLogger.d('ShaderService: Applied ${preset.name} with ${shaderPaths.length} shaders');
    }
  }

  Future<void> _clearShaders() async {
    try {
      await _player.command(['change-list', 'glsl-shaders', 'clr', '']);
    } catch (e, st) {
      appLogger.w('ShaderService: Failed to clear shaders', error: e, stackTrace: st);
    }
  }

  /// Check if the current video content is HDR.
  Future<bool> _isHdrContent() async {
    try {
      // Check video color matrix for BT.2020 (HDR indicator)
      final colormatrix = await _player.getProperty('video-params/colormatrix');
      if (colormatrix?.contains('bt.2020') == true) {
        return true;
      }

      // Also check color primaries
      final primaries = await _player.getProperty('video-params/primaries');
      if (primaries?.contains('bt.2020') == true) {
        return true;
      }

      // Check for HDR transfer characteristics
      final gamma = await _player.getProperty('video-params/gamma');
      if (gamma?.contains('pq') == true || gamma?.contains('hlg') == true) {
        return true;
      }

      return false;
    } catch (e) {
      appLogger.d('ShaderService: HDR detection failed', error: e);
      return false;
    }
  }

  Future<void> disable() async {
    await applyPreset(ShaderPreset.none);
  }
}
