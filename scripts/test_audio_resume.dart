// Run with dart scripts/test_audio_resume.dart. No plugins or audio devices required.
import 'dart:async';
import 'dart:io';

import 'package:plezy/mpv/player/audio_output_hold.dart';
import 'package:plezy/mpv/player/audio_resume_preroll.dart';
import 'package:plezy/mpv/player/resume_audio_track.dart';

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

  final restarts = StreamController<void>.broadcast();
  var reject = false;
  final refill = AudioResumePreroll(
    restarted: restarts.stream,
    timeout: const Duration(milliseconds: 60),
    prime: () async {
      events.add('seek');
      if (reject) throw StateError('not seekable');
    },
    onFailure: (_) => events.add('rejected'),
  );
  Future<void> pause() async => events.add('pause');
  await refill.pause(pause, refill: false);
  check(await refill.resume(), 'healthy hardware should resume immediately');
  expect('pause');
  final pauseAck = Completer<void>();
  final pausing = refill.pause(() => pauseAck.future, refill: true);
  final immediate = refill.resume();
  check(refill.waiting && refill.playPending, 'rapid play passed pending pause');
  expect('');
  pauseAck.complete();
  await pausing;
  expect('seek');
  restarts.add(null);
  check(await immediate, 'restart did not release play');
  check(!refill.waiting && !restarts.hasListener, 'leaked restart listener');

  await refill.pause(pause, refill: true);
  final rapid = refill.resume();
  await refill.pause(pause, refill: true);
  restarts.add(null);
  check(!await rapid && refill.paused, 'a second pause was ignored');
  expect('pause seek pause');
  check(await refill.resume(), 'explicit play after second pause failed');
  await refill.pause(pause, refill: true);
  final oldPlay = refill.resume();
  refill.reset();
  check(!await oldPlay && !refill.paused, 'old play advanced replacement episode');
  expect('pause seek');

  final ack = Completer<void>();
  final userSeek = refill.pause(() => ack.future, refill: true);
  refill.seek();
  ack.complete();
  await userSeek;
  check(await refill.resume(), 'manual seek should own the restart');
  expect('');

  reject = true;
  await refill.pause(pause, refill: true);
  check(await refill.resume(), 'refused seek stranded transport');
  expect('pause seek rejected');
  reject = false;
  await refill.pause(pause, refill: false);
  final replacing = refill.reconfigure();
  check(refill.waiting, 'device reopen must refill');
  await replacing;
  check(await refill.resume() && !restarts.hasListener, 'missing restart did not time out');
  expect('pause seek');
  await refill.pause(pause, refill: false);
  final activating = Completer<void>();
  final trying = refill.resume(activate: () => activating.future);
  check(refill.playPending && refill.paused, 'audio activation failed to hold video');
  await refill.pause(pause, refill: false);
  activating.complete();
  check(!await trying && refill.paused, 'late activation resumed after Pause');
  expect('pause pause');
  try {
    await refill.resume(activate: () async => throw Exception('no audio session'));
    throw StateError('failed activation resumed video');
  } on Exception {
    check(refill.paused && !refill.playPending, 'failed activation lost retry state');
  }
  check(await refill.resume(activate: () async {}), 'activation retry failed');
  await restarts.close();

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
  track.paused(source, '5');
  final timeout = await track.prepare(
    source,
    current: () => true,
    missing: (_) async => throw TimeoutException('metadata late'),
    restore: (_) async => throw StateError('unknown selection was overwritten'),
    activate: () async => events.add('activate'),
    onInspectionFailure: (_) => events.add('metadata unavailable'),
  );
  check(timeout, 'late metadata blocked native playback');
  expect('metadata unavailable activate');

  track.paused(source, '5');
  final selecting = Completer<void>();
  final restoring = track.prepare(
    source,
    current: () => true,
    missing: (_) async => true,
    restore: (_) => selecting.future,
    activate: () async => events.add('activate'),
  );
  await settle();
  track.paused(source, '5');
  selecting.completeError(Exception('old route lost'));
  check(!await restoring, 'a stale track error affected new playback');
  expect('');

  track.paused(source, null);
  final session = Completer<void>();
  final waiting = track.prepare(
    source,
    current: () => true,
    missing: (_) async => false,
    restore: (_) async {},
    activate: () => session.future,
  );
  track.paused(source, null);
  session.complete();
  check(!await waiting, 'a stale session played after a second pause');
  stdout.writeln('Audio recovery and resume checks passed.');
}
