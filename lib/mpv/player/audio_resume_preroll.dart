import 'dart:async';

/// Refill an output that discards queued audio on pause or was replaced
/// while paused. mpv completes the seek command before the decoders restart.
/// Use the current source's restart event, with a bound for missing events.
final class AudioResumePreroll {
  AudioResumePreroll({
    required this.restarted,
    required this.prime,
    required this.onFailure,
    this.timeout = const Duration(milliseconds: 500),
  });

  final Stream<void> restarted;
  final Future<void> Function() prime;
  final void Function(Object) onFailure;
  final Duration timeout;

  int _intent = 0;
  int _session = 0;
  bool _paused = false;
  Completer<void>? _pending;
  StreamSubscription<void>? _listener;
  Timer? _timer;

  int get revision => _intent;
  bool get waiting => _pending != null;
  bool get paused => _paused;
  bool get playPending => _playPending;
  bool _playPending = false;

  /// Lock the play gate before the pause crosses the platform channel.
  /// A fast Play must not slip between the pause and the refill.
  Future<void> pause(Future<void> Function() send, {required bool refill}) async {
    ++_intent;
    _playPending = false;
    final session = _session;
    final first = !_paused;
    _paused = true;
    final pending = first && refill ? _begin() : null;
    try {
      await send();
    } catch (_) {
      if (session == _session && first) {
        _paused = false;
        _finish();
      }
      rethrow;
    }
    if (pending != null && identical(_pending, pending)) _refill(pending);
  }

  /// A real output can also change while the user has playback paused.
  Future<void> reconfigure() {
    final pending = _begin();
    _refill(pending);
    return pending.future;
  }

  Completer<void> _begin() {
    _finish();
    final pending = _pending = Completer<void>();
    _timer = Timer(timeout, _finish);
    return pending;
  }

  void _refill(Completer<void> pending) {
    _listener = restarted.listen((_) {
      if (identical(pending, _pending)) _finish();
    });
    unawaited(
      Future<void>.sync(prime).catchError((Object error) {
        if (!identical(pending, _pending)) return;
        _finish();
        onFailure(error);
      }),
    );
  }

  /// Only the latest Play can unpause. A seek takes over the refill but
  /// preserves the transport command. A stop or source swap retires both.
  Future<bool> resume({Future<void> Function()? activate}) async {
    final request = ++_intent;
    _playPending = true;
    try {
      if (activate != null) await activate();
      while (_pending != null && request == _intent) {
        await _pending!.future;
      }
      if (request != _intent) return false;
      _paused = false;
      return true;
    } catch (_) {
      if (request != _intent) return false;
      rethrow;
    } finally {
      if (request == _intent) _playPending = false;
    }
  }

  void seek() => _finish();

  void reset() {
    ++_session;
    ++_intent;
    _playPending = false;
    _paused = false;
    _finish();
  }

  void _finish() {
    _timer?.cancel();
    _timer = null;
    unawaited(_listener?.cancel());
    _listener = null;
    _pending?.complete();
    _pending = null;
  }
}
