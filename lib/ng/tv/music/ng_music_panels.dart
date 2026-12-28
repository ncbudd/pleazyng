import 'package:flutter/material.dart';

import '../../../i18n/strings.g.dart';
import '../../../media/media_item.dart';
import '../../../navigation/tv_screen_hooks.dart';
import '../../../services/music/music_audio_policy.dart';
import '../../../services/music/music_autoeq.dart';
import '../../../services/music/music_playback_service.dart';
import '../../../widgets/music/repeat_mode.dart';
import '../../../widgets/watched_indicator.dart';
import '../kit/ng_kit_theme.dart';
import '../kit/ng_overlays.dart';
import '../kit/ng_rows.dart';
import '../requests/ng_requests.dart';

/// The music play queue (his `QueueSheet`) as the kit's right-hand panel. His service keeps the queue, the shuffle
/// and repeat state and the jump; this only draws them. Menu on a row takes it out of the queue.
class NgQueuePanel extends StatelessWidget {
  const NgQueuePanel({super.key, required this.service});

  final MusicPlaybackService service;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: service,
      builder: (context, _) {
        final queue = service.queue;
        final current = service.currentIndex;
        return NgSheetFrame(
          title: t.music.queue,
          subtitle: t.music.trackCount(n: queue.length),
          width: 420,
          child: NgSheetList(
            initialOffset: current > 2 ? (current - 2) * 58.0 : 0,
            children: [
              NgRow(
                label: t.common.shuffle,
                icon: 'shuffle',
                small: true,
                end: NgRowEnd.toggle(service.shuffled),
                onPressed: service.toggleShuffle,
              ),
              NgRow(
                label: repeatModeLabel(service.repeatMode),
                icon: 'repeat',
                small: true,
                onPressed: () => service.setRepeatMode(nextRepeatMode(service.repeatMode)),
              ),
              NgRow(label: t.music.clearQueue, icon: 'x', small: true, onPressed: service.clearUpcoming),
              for (var i = 0; i < queue.length; i++) _track(queue, i, current),
            ],
          ),
        );
      },
    );
  }

  Widget _track(List<MediaItem> queue, int i, int current) {
    final item = queue[i];
    final session = service.queueSessionRevision;
    return NgRow(
      key: ValueKey('ng-queue-$i-${item.id}'),
      label: item.displayTitle,
      caption: item.trackArtistTitle,
      end: NgRowEnd.custom(WatchedCheck(item: item)),
      current: i == current,
      autofocus: i == current,
      onPressed: () {
        if (service.queueSessionRevision == session && i < service.queue.length) service.jumpTo(i);
      },
      onMenu: i == current
          ? null
          : () {
              if (service.queueSessionRevision == session && i < service.queue.length) service.removeAt(i);
            },
    );
  }
}

/// The signal path facts (his `showMusicSignalPath`) as a read-only list: [rows] are label and value pairs.
class NgSignalPathPanel extends StatelessWidget {
  const NgSignalPathPanel({super.key, required this.title, required this.rows});

  final String title;
  final List<(String, String)> rows;

  @override
  Widget build(BuildContext context) {
    return NgSheetFrame(
      title: title,
      width: 420,
      child: NgSheetList(
        children: [
          for (var i = 0; i < rows.length; i++)
            NgRow(label: rows[i].$1, caption: rows[i].$2, autofocus: i == 0, onPressed: () {}),
        ],
      ),
    );
  }
}

/// The headphone curve picker (his `pickMusicHeadphone`): the bundled AutoEq list, narrowed with a search row.
class NgHeadphonePanel extends StatefulWidget {
  const NgHeadphonePanel({super.key});

  @override
  State<NgHeadphonePanel> createState() => _NgHeadphonePanelState();
}

class _NgHeadphonePanelState extends State<NgHeadphonePanel> {
  late final _future = MusicAutoEq.load();
  String _query = '';

  Future<void> _search() async {
    final text = await ngTextInput(
      context,
      TvTextInputRequest(title: t.common.search, label: t.common.search, initial: _query, allowEmpty: true),
    );
    if (text != null && mounted) setState(() => _query = text.trim());
  }

  @override
  Widget build(BuildContext context) {
    return NgSheetFrame(
      title: t.musicTools.autoEqByJaakkoPasanen,
      width: 420,
      child: FutureBuilder<List<MusicHeadphonePreset>>(
        future: _future,
        builder: (context, snapshot) {
          final done = snapshot.connectionState == ConnectionState.done;
          final all = snapshot.data ?? const <MusicHeadphonePreset>[];
          final shown = done ? MusicAutoEq.search(all, _query) : const <MusicHeadphonePreset>[];
          return NgSheetList(
            children: [
              NgRow(
                label: t.common.search,
                icon: 'search',
                small: true,
                autofocus: true,
                end: NgRowEnd.value(_query, chevron: true),
                onPressed: _search,
              ),
              if (!done)
                NgRow(label: t.common.loading, small: true, onPressed: null)
              else if (snapshot.hasError)
                NgRow(label: t.musicExperience.error, small: true, onPressed: null)
              else if (shown.isEmpty)
                NgRow(label: t.common.notAvailable, small: true, onPressed: null),
              for (final p in shown.take(200))
                NgRow(
                  key: ValueKey('ng-hp-${p.name}-${p.source}'),
                  label: p.name,
                  small: true,
                  onPressed: () => Navigator.of(context).pop(p),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// Opens the queue panel for [service].
Future<void> showNgQueue(BuildContext context, MusicPlaybackService service) => showNgOverlay<void>(
  context,
  name: 'ng-queue',
  dim: NgKit.sheetDim,
  motion: NgOverlayMotion.fromRight,
  builder: (_) => NgQueuePanel(service: service),
);

/// Opens the headphone curve picker; null when closed with Back.
Future<MusicHeadphonePreset?> showNgHeadphonePicker(BuildContext context) => showNgOverlay<MusicHeadphonePreset>(
  context,
  name: 'ng-headphones',
  dim: NgKit.sheetDim,
  motion: NgOverlayMotion.fromRight,
  builder: (_) => const NgHeadphonePanel(),
);

/// The signal path of the playing track (the facts his `showMusicSignalPath` lists).
Future<void> showNgSignalPath(BuildContext context, MusicPlaybackService music) async {
  final path = music is MusicSignalPathService ? (music as MusicSignalPathService).signalPath : null;
  final output = music is MusicAudioControls
      ? await (music as MusicAudioControls).inspectAudioOutput()
      : const <String, String>{};
  if (!context.mounted) return;
  final s = t.musicExperience;
  String onOff(bool v) => v ? s.on : s.off;
  final rows = <(String, String)>[
    if (path != null) ...[
      (s.source, '${path.offline ? s.local : s.network} · ${path.method}'),
      (s.codec, path.codec ?? s.unknown),
      (s.channels, path.channels?.toString() ?? s.unknown),
      (s.engine, path.engine),
      (
        s.processing,
        '${s.normalization}: ${onOff(path.normalization)}, ${s.equalizer}: ${onOff(path.equalizer)}, ${s.fades}: ${onOff(path.fades)}',
      ),
    ],
    if (output['audio-params/samplerate'] case final v?) ('${s.source} · ${t.fileInfo.sampleRate}', '$v Hz'),
    if (output['audio-out-params/samplerate'] case final v?)
      ('${t.videoSettings.audioOutput} · ${t.fileInfo.sampleRate}', '$v Hz'),
    if (output['audio-out-params/channel-count'] case final v?) ('${t.videoSettings.audioOutput} · ${s.channels}', v),
    if (output['audio-out-params/format'] case final v?) (t.fileInfo.codec, v),
    if (output['audio-device'] case final v?) (t.videoSettings.audioOutput, v),
    if (rows0(path, output)) (s.signalPath, s.outputUnknown),
  ];
  await showNgOverlay<void>(
    context,
    name: 'ng-signal-path',
    dim: NgKit.sheetDim,
    motion: NgOverlayMotion.fromRight,
    builder: (_) => NgSignalPathPanel(title: s.signalPath, rows: rows),
  );
}

bool rows0(Object? path, Map<String, String> output) => path == null && output.isEmpty;
