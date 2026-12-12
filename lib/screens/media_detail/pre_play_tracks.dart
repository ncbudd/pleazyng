import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../i18n/strings.g.dart';
import '../../media/media_item.dart';
import '../../media/media_server_client.dart';
import '../../media/media_server_user_profile.dart';
import '../../media/media_source_info.dart';
import '../../mpv/mpv.dart';
import '../../navigation/ui_hooks.dart';
import '../../providers/account_preferences_controller.dart';
import '../../services/playback_subtitle_resolver.dart';
import '../../services/playback_track_preview.dart';
import '../../services/settings_service.dart';
import '../../utils/app_logger.dart';
import '../../utils/provider_extensions.dart';
import '../../utils/video_player_navigation.dart';
import '../../widgets/dialog_action_button.dart';

/// "Choose tracks before playback" (Settings > Playback): what the pre-play dialog returned. [cancelled] means the
/// viewer backed out and playback must not start; a null [audio] is the automatic choice.
typedef PrePlaybackTrackChoice = ({bool cancelled, AudioTrack? audio, SubtitleTrack? subtitle});

const PrePlaybackTrackChoice noPrePlaybackTrackChoice = (cancelled: false, audio: null, subtitle: null);

/// Opens the dialog for [item]'s [source] (NG draws it through [UiHooks.prePlayTracks]) and returns the choice.
Future<PrePlaybackTrackChoice> showPrePlaybackTrackDialog(
  BuildContext context, {
  required MediaItem item,
  required MediaSourceInfo source,
  MediaServerUserProfile? profile,
  bool chooseOnly = false,
}) async {
  final result = await showDialog<({AudioTrack? audio, SubtitleTrack subtitle})>(
    context: context,
    builder: (context) => PrePlaybackTrackDialog(item: item, source: source, profile: profile, chooseOnly: chooseOnly),
  );
  if (result == null) return (cancelled: true, audio: null, subtitle: null);
  return (cancelled: false, audio: result.audio, subtitle: result.subtitle);
}

/// The media source Play would open for [item]: the saved version (or [mediaIndex] when the caller chose one),
/// with its track rows. Shared by the details screen's probe and [choosePlaybackTracksFor].
Future<({MediaSourceInfo? source, int? mediaIndex})> fetchPlaybackSource(
  MediaServerClient client,
  MediaItem item, {
  int? mediaIndex,
}) async {
  final ResolvedMediaVersionPreference? selection;
  if (mediaIndex == null) {
    selection = await resolveSavedMediaVersionFor(item);
  } else {
    final versions = item.mediaVersions ?? const [];
    final chosen = mediaIndex >= 0 && mediaIndex < versions.length ? versions[mediaIndex] : null;
    selection = (
      index: mediaIndex,
      sourceId: chosen == null || chosen.id.isEmpty ? null : chosen.id,
      name: chosen?.name,
      signature: chosen?.signature,
    );
  }
  final source = await client.fetchCachedMediaSourceInfo(
    item.id,
    mediaIndex: selection?.index ?? 0,
    mediaSourceId: selection?.sourceId,
    preferredVersionName: selection?.name,
    preferredVersionSignature: selection?.signature,
  );
  if (source == null) return (source: null, mediaIndex: null);
  return (source: source, mediaIndex: source.mediaIndex ?? selection?.index ?? 0);
}

/// For callers outside the details screen (the NG pages): when the setting is on and the server lists audio or
/// subtitle tracks for [target], asks first and returns the choice; otherwise returns "no choice, go ahead".
/// Anything that cannot be probed (offline, no client, a failed lookup) also goes ahead, as the details screen does.
Future<PrePlaybackTrackChoice> choosePlaybackTracksFor(
  BuildContext context,
  MediaItem target, {
  int? mediaIndex,
  bool force = false,
  bool chooseOnly = false,
}) async {
  // [force]: the viewer asked for the chooser (the detail pages' "Audio & subtitles"), whatever the setting says.
  final settings = await SettingsService.getInstance();
  if (!force && !settings.read(SettingsService.chooseTracksBeforePlayback)) return noPrePlaybackTrackChoice;
  if (!context.mounted) return noPrePlaybackTrackChoice;
  final client = context.getMediaClientForItemOrNull(target);
  if (client == null) return noPrePlaybackTrackChoice;
  final MediaItem item;
  final MediaSourceInfo source;
  try {
    final fetched = await client.fetchItem(target.id);
    if (fetched == null) return noPrePlaybackTrackChoice;
    item = fetched.copyWith(
      serverId: target.serverId ?? fetched.serverId,
      serverName: target.serverName ?? fetched.serverName,
    );
    final resolved = await fetchPlaybackSource(client, item, mediaIndex: mediaIndex);
    final found = resolved.source;
    if (found == null || !mediaSourceHasTrackRows(found)) return noPrePlaybackTrackChoice;
    source = found;
  } catch (e, stackTrace) {
    appLogger.d('Playback track probe failed for ${target.id}', error: e, stackTrace: stackTrace);
    return noPrePlaybackTrackChoice;
  }
  if (!context.mounted) return (cancelled: true, audio: null, subtitle: null);
  final profile = context.read<AccountPreferencesController?>()?.activePreferences;
  return showPrePlaybackTrackDialog(context, item: item, source: source, profile: profile, chooseOnly: chooseOnly);
}

class PrePlaybackTrackDialog extends StatefulWidget {
  final MediaItem item;
  final MediaSourceInfo source;
  final MediaServerUserProfile? profile;

  /// Only sets the pick: the confirm button reads Done instead of Play.
  final bool chooseOnly;

  const PrePlaybackTrackDialog({
    super.key,
    required this.item,
    required this.source,
    required this.profile,
    this.chooseOnly = false,
  });

  @override
  State<PrePlaybackTrackDialog> createState() => PrePlaybackTrackDialogState();
}

class PrePlaybackTrackDialogState extends State<PrePlaybackTrackDialog> {
  late final List<AudioTrack> _audioOptions = [
    AudioTrack.auto,
    ...PlaybackSubtitleResolver.audioTracksForSource(widget.source),
  ];
  late final List<SubtitleTrack> _subtitleOptions = [
    SubtitleTrack.off,
    for (final track in widget.source.subtitleTracks) PlaybackSubtitleResolver.subtitleTrackForSource(track),
  ];
  late AudioTrack _audio;
  late SubtitleTrack _subtitle;

  @override
  void initState() {
    super.initState();
    final preview = previewPlaybackTracks(
      widget.item,
      widget.source,
      profile: widget.profile,
      alwaysShowSubtitlesOnDevice:
          SettingsService.instanceOrNull?.read(SettingsService.alwaysShowSubtitlesOnDevice) ?? false,
    );
    _audio = preview?.audio == null
        ? AudioTrack.auto
        : _audioOptions.firstWhere(
            (track) => track.id == 'source:${preview!.audio!.id}',
            orElse: () => AudioTrack.auto,
          );
    _subtitle = preview?.subtitle == null
        ? SubtitleTrack.off
        : _subtitleOptions.firstWhere(
            (track) => track.id == 'source:${preview!.subtitle!.id}',
            orElse: () => SubtitleTrack.off,
          );
  }

  String _audioLabel(AudioTrack track) {
    if (track.id == AudioTrack.auto.id) return t.videoControls.trackSelectionAuto;
    final sourceId = int.tryParse(track.id.replaceFirst('source:', ''));
    final sourceTrack = widget.source.audioTracks.where((entry) => entry.id == sourceId).firstOrNull;
    return sourceTrack?.label.joined ?? track.title ?? t.videoControls.audioLabel;
  }

  String _subtitleLabel(SubtitleTrack track) {
    if (track.id == SubtitleTrack.off.id) return t.common.off;
    final sourceId = int.tryParse(track.id.replaceFirst('source:', ''));
    final sourceTrack = widget.source.subtitleTracks.where((entry) => entry.id == sourceId).firstOrNull;
    return sourceTrack?.label.joined ?? track.title ?? t.videoControls.subtitlesLabel;
  }

  void _play() =>
      Navigator.of(context).pop((audio: _audio.id == AudioTrack.auto.id ? null : _audio, subtitle: _subtitle));

  @override
  Widget build(BuildContext context) {
    // A front end may draw the dialog; the options and what Play returns stay ours.
    final custom = UiHooks.prePlayTracks?.call(
      context,
      PrePlayTracksRequest(
        title: widget.item.displayTitle,
        audio: [for (final track in _audioOptions) PrePlayTrackOption(label: _audioLabel(track))],
        subtitles: [for (final track in _subtitleOptions) PrePlayTrackOption(label: _subtitleLabel(track))],
        initialAudio: _audioOptions.indexOf(_audio),
        initialSubtitle: _subtitleOptions.indexOf(_subtitle),
        onCancel: () => Navigator.of(context).pop(),
        chooseOnly: widget.chooseOnly,
        onPlay: (audio, subtitle) {
          _audio = _audioOptions[audio];
          _subtitle = _subtitleOptions[subtitle];
          _play();
        },
      ),
    );
    return custom ?? _buildAlert(context);
  }

  Widget _buildAlert(BuildContext context) => AlertDialog(
    title: Text(t.videoControls.trackSelectionTitle),
    content: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 520),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DropdownButtonFormField<AudioTrack>(
            initialValue: _audio,
            decoration: InputDecoration(labelText: t.videoControls.audioLabel),
            items: [
              for (final track in _audioOptions)
                DropdownMenuItem(
                  value: track,
                  child: Text(_audioLabel(track), maxLines: 2, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (value) => setState(() => _audio = value ?? AudioTrack.auto),
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<SubtitleTrack>(
            initialValue: _subtitle,
            decoration: InputDecoration(labelText: t.videoControls.subtitlesLabel),
            items: [
              for (final track in _subtitleOptions)
                DropdownMenuItem(
                  value: track,
                  child: Text(_subtitleLabel(track), maxLines: 2, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (value) => setState(() => _subtitle = value ?? SubtitleTrack.off),
          ),
        ],
      ),
    ),
    actions: [
      DialogActionButton(onPressed: () => Navigator.of(context).pop(), label: t.common.cancel),
      DialogActionButton(
        autofocus: true,
        onPressed: _play,
        label: widget.chooseOnly ? t.ng.done : t.common.play,
        isPrimary: true,
      ),
    ],
  );
}
