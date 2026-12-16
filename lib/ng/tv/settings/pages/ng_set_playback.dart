import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../i18n/presentation_formats.dart';
import '../../../../i18n/strings.g.dart';
import '../../../../models/audio_channel_limit.dart';
import '../../../../models/transcode_quality_preset.dart';
import '../../../../screens/settings/playback_settings_screen.dart';
import '../../../../services/motion_processing_service.dart';
import '../../../../services/settings_service.dart';
import '../../../../utils/audio_channel_limit_labels.dart';
import '../../../../utils/platform_detector.dart';
import '../../../../utils/quality_preset_labels.dart';
import '../../../../widgets/motion_smoothing_labels.dart';
import '../../../../widgets/settings_builder.dart';
import '../../../core/prefs/ng_prefs.dart';
import '../../kit/ng_dialogs.dart';
import '../../kit/ng_rows.dart';
import '../ng_settings.dart';
import '../ng_settings_rows.dart';

const _skipSeconds = <int>[5, 10, 15, 20, 30, 45, 60, 90, 120];
const _boostDb = <int>[0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12];
const _volumeLimits = <int>[100, 125, 150, 175, 200, 250, 300];

String _seconds(int value) => '${formatDecimal(value, maximumDecimals: 0)} ${t.settings.secondsShort}';

/// Playback (set-04).
class NgSetPlayback extends StatelessWidget {
  const NgSetPlayback({super.key});

  @override
  Widget build(BuildContext context) {
    final p = t.ng.s3.set.playback;
    return NgSettingsPage(
      title: p.title,
      children: [
        NgPrefChoice<NgPlayChoice>(
          pref: NgPrefs.playChoicePref,
          label: p.whenPlay,
          options: [(NgPlayChoice.bestAvailable, p.whenPlayBest), (NgPlayChoice.lastChoice, p.whenPlayLast)],
        ),
        NgPrefChoice<TranscodeQualityPreset>(
          pref: SettingsService.defaultQualityPreset,
          label: p.qualityAtHome,
          options: [for (final preset in TranscodeQualityPreset.displayOrder) (preset, qualityPresetLabel(preset))],
        ),
        _AwayQualityRow(label: p.qualityAwayFromHome),
        NgPrefSwitch(pref: SettingsService.autoPlayNextEpisode, label: p.playNextEpisodeByItself),
        _SkipIntrosSwitch(label: p.skipIntrosByItself),
        NgPrefStepper<int>(
          pref: SettingsService.seekTimeLarge,
          label: p.skipForward,
          values: _skipSeconds,
          format: _seconds,
        ),
        NgPrefStepper<int>(
          pref: SettingsService.seekTimeSmall,
          label: p.skipBack,
          values: _skipSeconds,
          format: _seconds,
        ),
        NgPageRow(label: p.videoAndHdr, page: (_) => const NgSetPlaybackVideo()),
        NgPageRow(label: p.soundOutput, page: (_) => const NgSetPlaybackSound()),
        NgPageRow(label: p.advanced, page: (_) => const PlaybackSettingsScreen()),
      ],
    );
  }
}

/// "Quality away from home": remoteQualityPreset, where null means "same as at home". Not an NgPrefChoice because
/// that row reads a null pick as "dialog dismissed", so the null option could never be chosen.
class _AwayQualityRow extends StatelessWidget {
  const _AwayQualityRow({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    const pref = SettingsService.remoteQualityPreset;
    final presets = TranscodeQualityPreset.displayOrder;
    final options = <(int, String)>[
      (0, t.settings.remoteQualitySameAsDefault),
      for (var i = 0; i < presets.length; i++) (i + 1, qualityPresetLabel(presets[i])),
    ];
    return ValueListenableBuilder<TranscodeQualityPreset?>(
      valueListenable: SettingsService.instance.listenable(pref),
      builder: (context, value, _) {
        final at = value == null ? 0 : presets.indexOf(value) + 1;
        return NgRow(
          label: label,
          end: NgRowEnd.value(options[at].$2),
          onPressed: () async {
            final picked = await showNgChoiceDialog<int>(context, title: label, options: options, current: at);
            if (picked == null || picked == at || !context.mounted) return;
            await ngWritePref(context, pref, picked == 0 ? null : presets[picked - 1]);
          },
        );
      },
    );
  }
}

/// "Skip intros by itself": on when skipIntroMode is auto; turning it off leaves the skip button.
class _SkipIntrosSwitch extends StatelessWidget {
  const _SkipIntrosSwitch({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<SkipMarkerMode>(
    valueListenable: SettingsService.instance.listenable(SettingsService.skipIntroMode),
    builder: (context, mode, _) => NgSwitchRow(
      label: label,
      value: mode == SkipMarkerMode.auto,
      onChanged: (on) => unawaited(
        ngWritePref(context, SettingsService.skipIntroMode, on ? SkipMarkerMode.auto : SkipMarkerMode.button),
      ),
    ),
  );
}

/// Playback › Video and HDR (set-05). Rows follow the engine conditions of Keith's PlaybackSettingsScreen.
class NgSetPlaybackVideo extends StatelessWidget {
  const NgSetPlaybackVideo({super.key});

  @override
  Widget build(BuildContext context) => SettingsBuilder(
    prefs: [SettingsService.videoBackendPref, SettingsService.disableDolbyVision],
    builder: (context) {
      final p = t.ng.s3.set.playbackVideo;
      final s = t.settings;
      final engine = SettingsService.selectedVideoEngine;
      final mpv = engine == 'mpv';
      final exo = engine == 'exoplayer';
      final dolbyVisionOff = SettingsService.instance.read(SettingsService.disableDolbyVision);
      return NgSettingsPage(
        title: t.ng.s3.set.playback.videoAndHdr,
        children: [
          if (PlatformDetector.usesNativeTvMedia())
            NgPrefSwitch(
              pref: SettingsService.webOsHdDetail,
              label: 'HD detail (experimental)',
              caption: PlatformDetector.isWebOSBuild()
                  ? 'Reduce grain and sharpen 8-bit SDR HD with motion smoothing off. 10-bit video plays natively.'
                  : 'Reduce grain and sharpen SDR HD with motion smoothing off. Includes 10-bit HEVC up to 24 fps.',
            ),
          if (PlatformDetector.isTVDevice() && !PlatformDetector.usesNativeTvMedia() && (mpv || exo))
            NgPrefSwitch(
              pref: SettingsService.webOsHdDetail,
              label: 'HD detail (experimental)',
              caption: exo
                  ? 'Use Lanczos upscaling for SDR HD on larger screens.'
                  : 'Reduce grain and sharpen SDR HD. Your selected shader takes priority.',
            ),
          if (mpv || exo || engine == 'tvmpv' || engine == 'gstreamer')
            NgPrefChoice<bool>(
              pref: SettingsService.enableHardwareDecoding,
              label: p.decoder,
              caption: p.decoderHint,
              options: [(true, p.hardware), (false, p.software)],
            ),
          if (exo || (mpv && !dolbyVisionOff))
            NgPrefChoice<DvConversionModePreference>(
              pref: SettingsService.dvConversionMode,
              label: p.dolbyVision,
              caption: p.dolbyVisionHint,
              options: [
                (DvConversionModePreference.auto, s.dvConversionAuto),
                (DvConversionModePreference.disabled, s.dvConversionNative),
                (DvConversionModePreference.dv81, s.dvConversionDv81),
                (DvConversionModePreference.hevcStrip, s.dvConversionHevcStrip),
              ],
            ),
          if (mpv)
            NgPrefChoice<HdrSdrConversion>(
              pref: SettingsService.hdrSdrConversion,
              label: p.hdrOnNonHdrScreen,
              options: [
                (HdrSdrConversion.auto, s.hdrSdrConversionAuto),
                (HdrSdrConversion.device, s.hdrSdrConversionDevice),
                (HdrSdrConversion.player, s.hdrSdrConversionPlayer),
              ],
            ),
          NgPrefSwitch(pref: SettingsService.matchContentFrameRate, label: p.matchFrameRate),
          NgPrefSwitch(pref: SettingsService.matchContentResolution, label: p.matchResolution),
          _MotionSmoothingRow(key: ValueKey(engine), engine: engine, label: p.motionSmoothing),
        ],
      );
    },
  );
}

/// "Motion smoothing": motionProcessingMode over the modes this device and engine offer (as Keith's tile does).
class _MotionSmoothingRow extends StatefulWidget {
  const _MotionSmoothingRow({super.key, required this.engine, required this.label});

  final String engine;
  final String label;

  @override
  State<_MotionSmoothingRow> createState() => _MotionSmoothingRowState();
}

class _MotionSmoothingRowState extends State<_MotionSmoothingRow> {
  late final Future<MotionSmoothingCapabilities> _detected = MotionSmoothingCapabilities.detect(widget.engine);

  @override
  Widget build(BuildContext context) => FutureBuilder<MotionSmoothingCapabilities>(
    future: _detected,
    builder: (context, snapshot) {
      final capabilities = snapshot.data ?? MotionSmoothingCapabilities.forBackend(widget.engine);
      return NgPrefChoice(
        pref: SettingsService.motionProcessingMode,
        label: widget.label,
        options: [for (final mode in capabilities.modes) (mode, capabilities.label(mode))],
      );
    },
  );
}

/// Playback › Sound output: Keith's audio output settings, with his visibility and enablement rules.
class NgSetPlaybackSound extends StatelessWidget {
  const NgSetPlaybackSound({super.key});

  @override
  Widget build(BuildContext context) => SettingsBuilder(
    prefs: [SettingsService.videoBackendPref, SettingsService.audioChannelLimit, SettingsService.audioNormalization],
    builder: (context) {
      final p = t.ng.s3.set.playbackSound;
      final s = t.settings;
      final svc = SettingsService.instance;
      final exo = SettingsService.selectedVideoEngine == 'exoplayer';
      final stored = svc.read(SettingsService.audioChannelLimit);
      final limit = exo ? stored.onExoPlayer : stored;
      final normalizing = svc.read(SettingsService.audioNormalization);
      return NgSettingsPage(
        title: t.ng.s3.set.playback.soundOutput,
        children: [
          if (PlatformDetector.supportsAudioPassthrough()) ...[
            NgPrefSwitch(pref: SettingsService.audioPassthrough, label: p.passthrough, enabled: !normalizing),
            NgPrefSwitch(pref: SettingsService.receiverAc3, label: p.receiverAc3, enabled: !normalizing),
          ],
          if (!PlatformDetector.usesNativeTvMedia()) ...[
            NgPrefChoice<AudioChannelLimit>(
              pref: SettingsService.audioChannelLimit,
              label: p.channelLimit,
              options: [
                for (final option in AudioChannelLimit.available(exoPlayer: exo))
                  (option, audioChannelLimitLabel(option)),
              ],
            ),
            if (limit == AudioChannelLimit.stereo)
              NgPrefStepper<int>(
                pref: SettingsService.downmixCenterBoost,
                label: p.dialogueBoost,
                values: _boostDb,
                format: (v) => s.downmixCenterBoostValue(db: formatDecimal(v, maximumDecimals: 0)),
              ),
            if (limit != AudioChannelLimit.original)
              NgPrefSwitch(pref: SettingsService.audioDownmixNormalize, label: p.downmixNormalize),
          ],
          if (!PlatformDetector.isTizenBuild())
            NgPrefStepper<int>(
              pref: SettingsService.maxVolume,
              label: p.volumeLimit,
              values: _volumeLimits,
              format: (v) => s.maxVolumePercent(percent: formatDecimal(v, maximumDecimals: 0)),
            ),
        ],
      );
    },
  );
}
