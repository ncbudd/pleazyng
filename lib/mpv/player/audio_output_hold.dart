import 'dart:async';

/// The null output accepts and discards samples. Keep the media timeline
/// paused while the native output recovery loop is trying real devices.
/// Temporary absence of an AO during a reload is not evidence of recovery.
final class AudioOutputHold {
  AudioOutputHold({
    required this.pause,
    required this.prime,
    required this.play,
    required this.changed,
    required this.onFailure,
  });

  final Future<void> Function() pause;
  final Future<void> Function() prime;
  final Future<void> Function() play;
  final void Function(bool) changed;
  final void Function(Object) onFailure;
  int _epoch = 0;
  bool _held = false;
  bool _restoring = false;
  bool _wantsPlay = false;
  Future<void> _paused = Future<void>.value();

  bool get active => _held;
  bool get wantsPlay => _wantsPlay;

  // A pause during an outage must win, including during a resynchronizing seek.
  bool request(bool playing) {
    if (!_held) return false;
    _wantsPlay = playing;
    return true;
  }

  void reset() {
    ++_epoch;
    _restoring = false;
    _wantsPlay = false;
    if (_held) {
      _held = false;
      changed(false);
    }
  }

  void observe(String? output, {required bool playing}) {
    if (output == null || output.isEmpty) return;
    if (output == 'null') {
      if (_held && !_restoring) return;
      if (!_held) _wantsPlay = playing;
      _held = true;
      _restoring = false;
      final epoch = ++_epoch;
      changed(true);
      _paused = _stopClock(epoch);
    } else if (_held && !_restoring) {
      _restoring = true;
      unawaited(_restore(_epoch));
    }
  }

  Future<void> _stopClock(int epoch) async {
    try {
      await pause();
    } catch (error) {
      if (epoch != _epoch) return;
      reset();
      onFailure(error);
    }
  }

  Future<void> _restore(int epoch) async {
    try {
      await _paused;
      if (epoch != _epoch) return;
      await prime();
      if (epoch != _epoch) return;
      final resume = _wantsPlay;
      _held = false;
      _restoring = false;
      changed(false);
      if (resume && epoch == _epoch) await play();
    } catch (error) {
      if (epoch != _epoch) return;
      reset();
      onFailure(error);
    }
  }
}
