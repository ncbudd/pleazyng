import 'dart:async';

import 'package:flutter/material.dart';

import '../../../media/media_backend.dart';
import '../../../media/media_item.dart';
import '../../../media/media_kind.dart';
import '../../../navigation/ui_hooks.dart';
import '../kit/ng_buttons.dart';
import '../player/ng_player_dialogs.dart';

/// Debug-only (`--dart-define=NG_PREVIEW=prompts`): the player's Still watching prompt, the missing-episode dialog
/// and the pre-play track dialog over a dark frame, each opened by a pill, with made-up data. Nothing is played;
/// the pills only say what each choice would do, at the top.
class NgPromptsPreview extends StatefulWidget {
  const NgPromptsPreview({super.key});

  @override
  State<NgPromptsPreview> createState() => _NgPromptsPreviewState();
}

class _NgPromptsPreviewState extends State<NgPromptsPreview> {
  final _countdown = ValueNotifier<int>(30);
  final _pause = FocusNode(debugLabel: 'preview-pause');
  final _continue = FocusNode(debugLabel: 'preview-continue');
  Timer? _timer;
  bool _stillWatching = false;
  String _said = 'Pick a prompt';

  @override
  void dispose() {
    _timer?.cancel();
    _countdown.dispose();
    _pause.dispose();
    _continue.dispose();
    super.dispose();
  }

  void _say(String text) => setState(() => _said = text);

  void _closeStillWatching(String said) {
    _timer?.cancel();
    setState(() {
      _stillWatching = false;
      _said = said;
    });
  }

  void _openStillWatching() {
    _countdown.value = 30;
    setState(() => _stillWatching = true);
    WidgetsBinding.instance.addPostFrameCallback((_) => _continue.requestFocus());
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      _countdown.value -= 1;
      if (_countdown.value <= 0) _closeStillWatching('Timed out: would pause');
    });
  }

  MediaItem _episode(int number, {String? server}) => MediaItem(
    id: 'preview-$number',
    backend: MediaBackend.plex,
    kind: MediaKind.episode,
    title: 'A made-up episode',
    index: number,
    serverId: 'preview',
    serverName: server,
  );

  Future<void> _openMissing() async {
    final next = _episode(5);
    final copy = Future<MediaItem?>.delayed(const Duration(seconds: 2), () => _episode(4, server: 'Preview server'));
    final result = await showDialog<MediaItem>(
      context: context,
      builder: (dialog) => ngMissingEpisodeDialogBuilder(
        dialog,
        MissingEpisodeDialogRequest(
          missing: 4,
          next: next,
          copy: copy,
          onCancel: () => Navigator.pop(dialog),
          onPlayCopy: (episode) => Navigator.pop(dialog, episode),
          onPlayLater: () => Navigator.pop(dialog, next),
        ),
      )!,
    );
    _say(result == null ? 'Cancelled' : 'Would play episode ${result.index} (${result.serverName ?? 'this server'})');
  }

  Future<void> _openTracks() async {
    const audio = [
      PrePlayTrackOption(label: 'Automatic selection'),
      PrePlayTrackOption(label: 'English · DD+ 5.1'),
      PrePlayTrackOption(label: 'Español · DD 5.1'),
    ];
    const subtitles = [
      PrePlayTrackOption(label: 'Off'),
      PrePlayTrackOption(label: 'English · SRT'),
      PrePlayTrackOption(label: 'Español · SRT'),
    ];
    final result = await showDialog<(int, int)>(
      context: context,
      builder: (dialog) => ngPrePlayTracksBuilder(
        dialog,
        PrePlayTracksRequest(
          title: 'Preview show · S1 E4',
          audio: audio,
          subtitles: subtitles,
          initialAudio: 1,
          initialSubtitle: 0,
          onCancel: () => Navigator.pop(dialog),
          onPlay: (a, s) => Navigator.pop(dialog, (a, s)),
        ),
      )!,
    );
    _say(result == null ? 'Cancelled' : 'Would play with ${audio[result.$1].label}, ${subtitles[result.$2].label}');
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xFF14110F),
    body: Stack(
      fit: StackFit.expand,
      children: [
        Padding(
          padding: const EdgeInsets.all(48),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(_said, style: const TextStyle(color: Color(0xFFF6EFE7), fontSize: 16)),
              const SizedBox(height: 24),
              NgPill(label: 'Still watching', autofocus: true, onPressed: _openStillWatching),
              const SizedBox(height: 12),
              NgPill(label: 'Missing episode', onPressed: () => unawaited(_openMissing())),
              const SizedBox(height: 12),
              NgPill(label: 'Choose tracks', onPressed: () => unawaited(_openTracks())),
            ],
          ),
        ),
        if (_stillWatching)
          NgStillWatchingCard(
            request: StillWatchingPromptRequest(
              countdown: _countdown,
              totalSeconds: 30,
              pauseFocusNode: _pause,
              continueFocusNode: _continue,
              onPause: () => _closeStillWatching('Stop: would pause'),
              onContinue: () => _closeStillWatching('Keep watching: would carry on'),
            ),
          ),
      ],
    ),
  );
}
