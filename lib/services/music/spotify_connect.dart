import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../utils/abortable_http_request.dart';

enum SpotifyFailure implements Exception { token, denied, missing, limited, unavailable }

enum SpotifyCommand { play, pause, previous, next }

typedef SpotifyDevice = ({String id, String name, String type, bool active});
typedef SpotifyTrack = ({String id, String title, String artist});

/// One in-memory remote control session. Only the Spotify device plays media.
final class SpotifyConnect {
  SpotifyConnect(String token, {http.Client? client}) : _token = _validate(token), _client = client ?? http.Client();

  static const name = 'Spotify Connect';
  static const plan = 'Spotify Premium';
  static const scopes = 'user-read-playback-state · user-modify-playback-state';
  static final _id = RegExp(r'^[a-zA-Z0-9_-]{1,128}$');
  static final _track = RegExp(r'^[a-zA-Z0-9]{22}$');

  static String _validate(String raw) {
    final token = raw.trim();
    if (token.length < 16 || token.length > 2048 || !RegExp(r'^[A-Za-z0-9._~+/=-]+$').hasMatch(token)) {
      throw SpotifyFailure.token;
    }
    return token;
  }

  final http.Client _client;
  final _cancel = Completer<void>();
  String _token;
  final _devices = <String>{};
  final _tracks = <String>{};
  int _search = 0;
  int _refresh = 0;

  void close() {
    if (_cancel.isCompleted) return;
    _token = '';
    _devices.clear();
    _tracks.clear();
    _cancel.complete();
    _client.close();
  }

  Future<Map<String, dynamic>> _request(String method, String path, {Map<String, String>? query, Object? body}) async {
    if (_cancel.isCompleted) throw SpotifyFailure.token;
    try {
      final response = await sendAbortableHttpRequest(
        _client,
        method,
        Uri.https('api.spotify.com', '/v1/$path', query),
        headers: {'Authorization': 'Bearer $_token', if (body != null) 'Content-Type': 'application/json'},
        body: body == null ? null : jsonEncode(body),
        timeout: const Duration(seconds: 15),
        followRedirects: false,
        abortTrigger: _cancel.future,
        maxResponseBytes: 2 << 20,
      );
      if (_cancel.isCompleted) throw SpotifyFailure.token;
      switch (response.statusCode) {
        case 200:
        case 202:
        case 204:
          if (method != 'GET') return {};
          return jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
        case 401:
          close();
          throw SpotifyFailure.token;
        case 403:
          throw SpotifyFailure.denied;
        case 404:
          throw SpotifyFailure.missing;
        case 429:
          throw SpotifyFailure.limited;
        default:
          throw SpotifyFailure.unavailable;
      }
    } on SpotifyFailure {
      rethrow;
    } on Object {
      // Never pass response bodies, request headers or search terms to the UI.
      throw SpotifyFailure.unavailable;
    }
  }

  static String _label(Object? text) =>
      text is String && text.length <= 256 && !text.contains(RegExp(r'[\x00-\x1f]')) ? text.trim() : '';

  Future<List<SpotifyDevice>> devices() async {
    final generation = ++_refresh;
    _devices.clear();
    final data = await _request('GET', 'me/player/devices');
    if (_cancel.isCompleted || generation != _refresh) return [];
    final rows = data['devices'];
    if (rows is! List) throw SpotifyFailure.unavailable;
    final result = <SpotifyDevice>[];
    for (final row in rows.whereType<Map>().take(200)) {
      final id = row['id'];
      final name = _label(row['name']);
      if (id is! String || !_id.hasMatch(id) || name.isEmpty || row['is_restricted'] != false || !_devices.add(id)) {
        continue;
      }
      result.add((id: id, name: name, type: _label(row['type']), active: row['is_active'] == true));
    }
    return result;
  }

  Future<List<SpotifyTrack>> search(String input) async {
    final generation = ++_search;
    _tracks.clear();
    final term = _label(input);
    if (term.isEmpty || term.length > 160) return [];
    final data = await _request('GET', 'search', query: {'type': 'track', 'limit': '10', 'q': term});
    if (_cancel.isCompleted || generation != _search) return [];
    if (data case {'tracks': {'items': final List items}}) {
      final result = <SpotifyTrack>[];
      for (final item in items.whereType<Map>().take(10)) {
        final id = item['id'];
        final title = _label(item['name']);
        if (id is! String ||
            !_track.hasMatch(id) ||
            title.isEmpty ||
            item['is_playable'] == false ||
            item['is_local'] == true ||
            !_tracks.add(id)) {
          continue;
        }
        final artists = item['artists'];
        final artist = artists is List
            ? artists.whereType<Map>().take(5).map((a) => _label(a['name'])).where((s) => s.isNotEmpty).join(', ')
            : '';
        result.add((id: id, title: title, artist: artist));
      }
      return result;
    }
    throw SpotifyFailure.unavailable;
  }

  Future<void> command(String device, SpotifyCommand command, {String? track}) async {
    if (!_devices.contains(device)) throw SpotifyFailure.missing;
    if (track != null && (command != SpotifyCommand.play || !_tracks.contains(track))) throw SpotifyFailure.unavailable;
    final skip = command == SpotifyCommand.next || command == SpotifyCommand.previous;
    await _request(
      skip ? 'POST' : 'PUT',
      'me/player/${command.name}',
      query: {'device_id': device},
      body: track == null
          ? null
          : {
              'uris': ['spotify:track:$track'],
            },
    );
  }
}
