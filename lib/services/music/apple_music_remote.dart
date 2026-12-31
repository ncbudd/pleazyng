// A paired television can select only an entry returned in the most recent
// search on this connection. No catalog tokens, URLs or account IDs cross it.
class AppleMusicRemote<T> {
  AppleMusicRemote({
    required this.search,
    required this.describe,
    required this.play,
    required this.command,
    required this.state,
  });

  final Future<List<T>> Function(String) search;
  final Map<String, String> Function(T) describe;
  final Future<void> Function(List<T>, int) play;
  final Future<void> Function(String) command;
  final Map<String, dynamic> Function() state;
  List<T> _results = const [];
  int _revision = 0;
  bool _busy = false;
  bool _ownsQueue = false;

  Future<Map<String, dynamic>?> handle(Map<String, dynamic>? message, bool Function() current) async {
    final id = message?['id'];
    final action = message?['action'];
    if (!current() || message?['version'] != 1 || id is! int || id < 1 || action is! String) return null;
    final response = <String, dynamic>{'version': 1, 'id': id};
    if (_busy) return {...response, 'error': 'busy'};
    _busy = true;
    try {
      if (action == 'search') {
        final term = message?['term'];
        if (term is! String || term.trim().isEmpty || term.length > 160) return null;
        _results = const [];
        _revision = id;
        final results = await search(term.trim());
        if (!current()) return null;
        _results = results.take(20).toList(growable: false);
        response['results'] = _results.map(describe).toList(growable: false);
      } else if (action == 'play') {
        final index = message?['index'];
        if (message?['revision'] != _revision || index is! int || index < 0 || index >= _results.length) {
          return {...response, 'error': 'expired'};
        }
        _ownsQueue = false;
        await play(_results, index);
        _ownsQueue = true;
      } else if (_ownsQueue && const {'toggle', 'previous', 'next', 'stop', 'status'}.contains(action)) {
        await command(action);
        if (action == 'stop') _ownsQueue = false;
      } else {
        return {...response, 'error': 'unavailable'};
      }
      if (!current()) return null;
      if (_ownsQueue) response.addAll(state());
      return response;
    } on Object {
      return current() ? {...response, 'error': 'unavailable'} : null;
    } finally {
      _busy = false;
    }
  }
}
