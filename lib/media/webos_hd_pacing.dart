/// Measures texture updates during continuous playback only. A seek, pause,
/// cache stall or discontinuous polling invalidates the current window.
class WebOsHdPacing {
  int activeMs = 0;
  int updates = 0;
  int? _lastMs, _position, _frames;
  int _windowMs = 0, _windowFrames = 0;

  void interrupt() {
    _lastMs = null;
    _windowFrames = _windowMs = 0;
  }

  bool sample({
    required int nowMs,
    required int positionMs,
    required int frames,
    required double fps,
    required bool active,
  }) {
    if (!active) {
      interrupt();
      return false;
    }
    final elapsed = nowMs - (_lastMs ?? nowMs);
    final advance = positionMs - (_position ?? positionMs);
    final rendered = frames - (_frames ?? frames);
    if (elapsed <= 0 || elapsed > 1500 || advance < -100 || advance > elapsed + 750 || rendered < 0) {
      interrupt();
    } else {
      activeMs += elapsed;
      updates += rendered;
      _windowMs += elapsed;
      _windowFrames += rendered;
    }
    _lastMs = nowMs;
    _position = positionMs;
    _frames = frames;
    // A single ready redraw is not proof of continuous playback. Avoid a
    // four-second black screen when the texture never advances after Play.
    if (updates == 0 && _windowMs >= 1000 && fps >= 15 && fps <= 30.1) return true;
    if (_windowMs < 4000) return false;
    // Only abandon a sustained severe shortfall at normal playback speed.
    final slow = fps >= 15 && fps <= 30.1 && _windowFrames * 1000 < _windowMs * fps * 0.7;
    _windowFrames = _windowMs = 0;
    return slow;
  }
}
