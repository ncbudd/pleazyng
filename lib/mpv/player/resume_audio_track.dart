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
    Future<void> Function()? activate,
    void Function(Exception)? onInspectionFailure,
  }) async {
    final revision = ++_revision;
    final track = _source == source ? _track : null;
    bool valid() => revision == _revision && current();
    try {
      if (track != null && valid()) {
        var lost = false;
        try {
          lost = await missing(track);
        } on Exception catch (error) {
          if (!valid()) return false;
          if (onInspectionFailure == null) rethrow;
          // An unavailable catalog alone cannot prove a lost selection.
          onInspectionFailure(error);
        }
        if (!valid()) return false;
        if (lost && _track == track) await restore(track);
      }
      if (_source == source && activate != null && valid()) await activate();
    } catch (_) {
      if (!valid()) return false;
      rethrow;
    }
    if (!valid()) return false;
    _source = null;
    _track = null;
    return true;
  }
}
