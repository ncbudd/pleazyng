// Run with dart scripts/test_audio_resume.dart. No plugins or audio devices required.
import 'dart:async';

import '../lib/mpv/player/audio_output_hold.dart';
import '../lib/mpv/player/resume_audio_track.dart';

void check(bool condition, String reason) {
  if (!condition) throw StateError(reason);
}

Future<void> settle() => Future<void>.delayed(Duration.zero);

Future<void> main() async {
  final events = <String>[];
  Completer<void>? priming;
  bool fail = false;
  final hold = AudioOutputHold(
    pause: () async => events.add('pause'),
    prime: () async {
      events.add('prime');
      if (fail) throw StateError('seek failed');
      await priming?.future;
    },
    play: () async => events.add('play'),
    changed: (held) => events.add(held ? 'hold' : 'release'),
    onFailure: (_) => events.add('error'),
  );
  void expect(String sequence) {
    check(events.join(' ') == sequence, '$events (expected $sequence)');
    events.clear();
  }

  void loss({bool playing = true}) => hold.observe('null', playing: playing);
  void found() => hold.observe('alsa', playing: false);
  found();
  check(!hold.request(true), 'normal resume must go to the player');
  expect('');
  loss();
  hold.observe(null, playing: false);
  hold.observe('', playing: false);
  loss(playing: false);
  check(hold.active && hold.wantsPlay, 'transient reload must retain play intent');
  found();
  found();
  await settle();
  expect('hold pause prime release play');
  loss(playing: false);
  found();
  await settle();
  expect('hold pause prime release');
  loss(playing: false);
  check(hold.request(true), 'resume during outage was lost');
  found();
  await settle();
  expect('hold pause prime release play');

  priming = Completer<void>();
  loss();
  found();
  await settle();
  check(hold.request(false), 'pause during recovery was lost');
  priming.complete();
  await settle();
  expect('hold pause prime release');

  priming = Completer<void>();
  loss();
  found();
  await settle();
  hold.reset();
  priming.complete();
  await settle();
  expect('hold pause prime release');

  priming = Completer<void>();
  loss();
  found();
  await settle();
  loss(playing: false);
  priming.complete();
  await settle();
  check(hold.active, 'stale recovery released a newer outage');
  found();
  await settle();
  expect('hold pause prime hold pause prime release play');

  fail = true;
  loss();
  found();
  await settle();
  expect('hold pause prime release error');
  check(!hold.active, 'seek failure left transport blocked');

  final track = ResumeAudioTrack();
  int source = 1;
  bool missing = false;
  Completer<void>? query;
  Future<bool> prepare() => track.prepare(
    source,
    current: () => true,
    missing: (id) async {
      events.add('check-$id');
      await query?.future;
      return missing;
    },
    restore: (id) async => events.add('restore-$id'),
  );
  track.paused(source, '3');
  check(await prepare(), 'normal resume failed');
  expect('check-3');
  missing = true;
  track.paused(source, '3');
  check(await prepare(), 'lost selection failed');
  expect('check-3 restore-3');
  track.paused(source, '3');
  ++source;
  check(await prepare(), 'new source inherited the old selection');
  expect('');
  track.paused(source, 'auto');
  check(await prepare(), 'auto selected a different language');
  expect('');
  track.paused(source, '1');
  query = Completer<void>();
  final stale = prepare();
  track.paused(source, '2');
  query.complete();
  check(!await stale, 'a later pause must supersede play');
  expect('check-1');
  track.paused(source, '1');
  query = Completer<void>();
  final selected = prepare();
  track.selected();
  query.complete();
  check(await selected, 'manual track change blocked playback');
  expect('check-1');
  print('Audio recovery and resume checks passed.');
}
