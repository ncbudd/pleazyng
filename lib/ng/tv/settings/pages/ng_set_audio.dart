import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../i18n/strings.g.dart';
import '../../../../models/audio_channel_limit.dart';
import '../../../../providers/account_preferences_controller.dart';
import '../../../../screens/settings/account_preferences_screen.dart';
import '../../../../screens/settings/subtitle_language_order_screen.dart';
import '../../../../services/account_preferences_accounts.dart';
import 'ng_set_music_sound.dart';
import 'ng_set_subtitle_style.dart';
import '../../../../services/settings_service.dart';
import '../../../../utils/audio_channel_limit_labels.dart';
import '../../../../utils/platform_detector.dart';
import '../../../../widgets/settings_builder.dart';
import '../../kit/ng_rows.dart';
import '../ng_settings.dart';
import '../ng_settings_rows.dart';

/// Audio and subtitles (set-06). Sound rows follow the conditions of NgSetPlaybackSound.
class NgSetAudioSubs extends StatelessWidget {
  const NgSetAudioSubs({super.key, this.accountRow});

  /// Keith's account preferences row (drawn as an S3 row by the settings hook); without it nothing is drawn.
  final WidgetBuilder? accountRow;

  @override
  Widget build(BuildContext context) => SettingsBuilder(
    prefs: [
      SettingsService.videoBackendPref,
      SettingsService.audioNormalization,
      SettingsService.subtitleLanguageOrder,
    ],
    builder: (context) {
      final p = t.ng.s3.set.audio;
      final svc = SettingsService.instance;
      final exo = SettingsService.selectedVideoEngine == 'exoplayer';
      final normalizing = svc.read(SettingsService.audioNormalization);
      final languages = svc.read(SettingsService.subtitleLanguageOrder);
      final accountRow = this.accountRow;
      return NgSettingsPage(
        title: p.title,
        children: [
          NgPageRow(
            label: p.subtitleLanguagesInOrder,
            value: languages.isEmpty ? null : languages.join(', '),
            page: (_) => const SubtitleLanguageOrderScreen(),
          ),
          NgPageRow(label: p.subtitleStyle, page: (_) => const NgSetSubtitleStyle()),
          if (!PlatformDetector.usesNativeTvMedia())
            NgPrefChoice<AudioChannelLimit>(
              pref: SettingsService.audioChannelLimit,
              label: p.soundChannels,
              options: [
                for (final option in AudioChannelLimit.available(exoPlayer: exo))
                  (option, audioChannelLimitLabel(option)),
              ],
            ),
          if (PlatformDetector.supportsAudioPassthrough())
            _CaptionSwitch(
              pref: SettingsService.audioPassthrough,
              label: p.sendSoundUntouched,
              caption: p.sendSoundUntouchedHint,
              enabled: !normalizing,
            ),
          _CaptionSwitch(pref: SettingsService.audioNormalization, label: p.nightMode, caption: p.nightModeHint),
          NgPageRow(label: t.ng.b11.music.soundTitle, page: (_) => const NgSetMusicSound()),
          // Keith's tile cut its subtitle after one line; the NG row wraps it to two.
          if (accountRow != null) const _AccountPreferencesRow(),
        ],
      );
    },
  );
}

/// A switch row with the board's second line; NgPrefSwitch has no caption.
class _CaptionSwitch extends StatelessWidget {
  const _CaptionSwitch({required this.pref, required this.label, required this.caption, this.enabled = true});

  final Pref<bool> pref;
  final String label;
  final String caption;
  final bool enabled;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: SettingsService.instance.listenable(pref),
    builder: (context, value, _) => NgSwitchRow(
      label: label,
      caption: caption,
      value: value,
      enabled: enabled,
      onChanged: (on) => unawaited(ngWritePref(context, pref, on)),
    ),
  );
}

/// Account preferences: the same entry as Keith's tile (the accounts the profile signed in with), as an NG row whose
/// long subtitle wraps to two lines.
class _AccountPreferencesRow extends StatelessWidget {
  const _AccountPreferencesRow();

  @override
  Widget build(BuildContext context) {
    final accounts = context.select<AccountPreferencesController, List<AccountPreferenceAccount>>((c) => c.accounts);
    if (accounts.isEmpty) return const SizedBox.shrink();
    final summary = accounts.length == 1
        ? t.accountPreferences.hubSubtitleSingle(account: accounts.single.target.label)
        : t.accountPreferences.hubSubtitleMultiple(count: accounts.length);
    return NgPageRow(
      label: t.accountPreferences.sectionTitle,
      caption: '$summary · ${t.accountPreferences.hubDescription}',
      captionLines: 2,
      page: (_) => AccountPreferencesScreen(targets: [for (final account in accounts) account.target]),
    );
  }
}
