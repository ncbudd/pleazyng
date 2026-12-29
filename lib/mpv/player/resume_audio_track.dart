/// Captures a concrete track in one playback session. Only repair a missing
/// selection. A native/user selection made while paused always takes priority.
final class ResumeAudioTrack {
  int _revision = 0;
  int get revision => _revision;
  int? _source;
  String? _track;

  void paused(int source, String? track) {
    ++_revision;
    _source = source;
    _track = track == 'auto' || track == 'no' || track == '' ? null : track;
  }

  void selected() {
    _track = null;
  }

  Future<bool> prepare(
    int source, {
    required bool Function() current,
    required Future<bool> Function(String) missing,
    required Future<void> Function(String) restore,
  }) async {
    final revision = ++_revision;
    final track = _source == source ? _track : null;
    bool valid() => revision == _revision && current();
    if (track != null && valid() && await missing(track)) {
      if (!valid()) return false;
      if (_track == track) await restore(track);
    }
    if (!valid()) return false;
    _track = null;
    return true;
  }
}
