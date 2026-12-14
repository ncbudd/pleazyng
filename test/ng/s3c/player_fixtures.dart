import 'package:flutter/material.dart';
import 'package:plezy/ng/core/player/ng_player_model.dart';

import 's3c_board.dart';

const avatarArt = 'art:kit-avatar-2009-backdrop.jpg';
const avatarLogo = 'art:kit-avatar-2009-logo.png';
const tedArt = 'art:kit-ted-lasso-2020-backdrop.jpg';
const tedStill = 'art:ted-s2e5.jpg';

/// Records every call; track choices are written back to [state] so the checks follow the player.
class FakePlayerCommands implements NgPlayerCommands {
  final List<String> calls = [];
  ValueNotifier<NgPlayerState>? state;

  @override
  void playPause() => calls.add('playPause');

  @override
  void seekTo(Duration position) => calls.add('seekTo ${position.inSeconds}');

  @override
  void skip() => calls.add('skip');

  @override
  void playNext() => calls.add('playNext');

  @override
  void playPrevious() => calls.add('playPrevious');

  @override
  void stop() => calls.add('stop');

  @override
  void openSubtitleOptions(BuildContext context) => calls.add('openSubtitleOptions');

  @override
  void dismissUpNext() => calls.add('dismissUpNext');

  @override
  void playQueueEntry(String id) => calls.add('playQueueEntry $id');

  @override
  void selectAudio(String id) {
    calls.add('selectAudio $id');
    final s = state;
    if (s == null) return;
    s.value = s.value.copyWith(
      audio: [
        for (final t in s.value.audio) NgPlayerTrack(id: t.id, label: t.label, detail: t.detail, selected: t.id == id),
      ],
    );
  }

  @override
  void selectSubtitle(String? id) {
    calls.add('selectSubtitle $id');
    final s = state;
    if (s == null) return;
    s.value = s.value.copyWith(
      subtitles: [
        for (final t in s.value.subtitles)
          NgPlayerTrack(id: t.id, label: t.label, detail: t.detail, selected: t.id == id),
      ],
    );
  }

  @override
  void openVersions(BuildContext context) => calls.add('openVersions');

  @override
  void openMore(BuildContext context) => calls.add('openMore');

  @override
  void openSubtitleTiming(BuildContext context) => calls.add('openSubtitleTiming');

  @override
  void openSubtitleStyle(BuildContext context) => calls.add('openSubtitleStyle');

  @override
  void openAudioTiming(BuildContext context) => calls.add('openAudioTiming');

  @override
  void findSubtitles(BuildContext context) => calls.add('findSubtitles');

  @override
  void openSecondSubtitle(BuildContext context) => calls.add('openSecondSubtitle');

  @override
  ImageProvider? thumbnailAt(Duration at) => null;

  @override
  void exit() => calls.add('exit');
}

Duration at(int h, int m, int s) => Duration(hours: h, minutes: m, seconds: s);

/// Twelve chapters about 13 minutes apart; 5 to 10 carry the board's names and times. A few have a still (the
/// only Avatar art in the test folder), the rest show the numbered tile.
List<NgPlayerChapter> avatarChapters() {
  final rows = <(Duration, String)>[
    (at(0, 0, 0), 'Arrival'),
    (at(0, 13, 5), 'The avatar program'),
    (at(0, 26, 20), 'Into the forest'),
    (at(0, 39, 30), 'Neytiri'),
    (at(0, 52, 10), 'First flight'),
    (at(1, 1, 44), 'The clan'),
    (at(1, 12, 40), 'The Tree of Souls'),
    (at(1, 24, 2), 'Bulldozers'),
    (at(1, 38, 15), 'Assault'),
    (at(1, 51, 30), 'Exile'),
    (at(2, 5, 10), 'Toruk Makto'),
    (at(2, 18, 40), 'The last battle'),
  ];
  const withStill = {5, 7, 8};
  return [
    for (var i = 0; i < rows.length; i++)
      NgPlayerChapter(start: rows[i].$1, title: rows[i].$2, thumbPath: withStill.contains(i + 1) ? avatarArt : null),
  ];
}

NgPlayerState avatarState() => NgPlayerState(
  title: 'Avatar',
  facts: '4K · HDR10 · English TrueHD Atmos 7.1',
  position: at(1, 12, 40),
  duration: at(2, 42, 0),
  playing: true,
  chapters: avatarChapters(),
  versionLabel: '4K',
  fineTune: const NgFineTune(
    subtitleTiming: '0.0 s',
    subtitleStyle: 'Medium',
    audioTiming: '0 ms',
    secondSubtitle: 'Off',
  ),
  audio: const [
    NgPlayerTrack(id: 'a-truehd', label: 'English', detail: 'TrueHD Atmos 7.1', selected: true),
    NgPlayerTrack(id: 'a-dd', label: 'English', detail: 'Dolby Digital 5.1'),
    NgPlayerTrack(id: 'a-commentary', label: 'Commentary', detail: 'AAC 2.0'),
    NgPlayerTrack(id: 'a-es', label: 'Español', detail: 'DD 5.1'),
  ],
  subtitles: const [
    NgPlayerTrack(id: 's-en', label: 'English', selected: true),
    NgPlayerTrack(id: 's-en-sdh', label: 'English', detail: 'SDH'),
    NgPlayerTrack(id: 's-es', label: 'Español'),
    NgPlayerTrack(id: 's-fr', label: 'Français'),
    NgPlayerTrack(id: 's-de', label: 'Deutsch'),
  ],
  queue: const [
    NgQueueEntry(id: 'q-1', title: 'Avatar: The Way of Water', subtitle: '2022 · 4K'),
    NgQueueEntry(id: 'q-2', title: 'Gravity', subtitle: '2013 · 3D'),
    NgQueueEntry(id: 'q-3', title: 'Life of Pi', subtitle: '2012 · 3D'),
  ],
);

Widget playerFrame(String art) => Image(image: BoardArt.resolve(art)!, fit: BoxFit.cover);

Widget playerArt(BuildContext context, String path) => Image(image: BoardArt.resolve(path)!, fit: BoxFit.cover);

String? focusLabel() => FocusManager.instance.primaryFocus?.debugLabel;
