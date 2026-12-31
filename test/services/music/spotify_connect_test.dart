import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:plezy/services/music/spotify_connect.dart';

const token = 'session-only-test-credential';
const id = '1111111111111111111111';
const second = '2222222222222222222222';
http.Response _json(Object data) => http.Response.bytes(utf8.encode(jsonEncode(data)), 200);
http.Response _results(String item) => _json({
  'tracks': {
    'items': [
      {
        'id': item,
        'name': 'Song',
        'artists': [
          {'name': 'Artíst'},
        ],
      },
      {'id': item, 'name': 'Duplicate'},
      {'id': 'not valid', 'name': 'Unsafe'},
      {'id': '3333333333333333333333', 'name': 'Blocked', 'is_playable': false},
      null,
    ],
  },
});

void main() {
  test('connector scopes commands to returned players and current search results', () async {
    final sent = <http.Request>[];
    final session = SpotifyConnect(
      token,
      client: MockClient((req) async {
        sent.add(req);
        expect(req.url.origin, 'https://api.spotify.com');
        expect(req.followRedirects, isFalse);
        expect(req.headers['authorization'], 'Bearer $token');
        expect(req.url.toString(), isNot(contains(token)));
        if (req.url.path.endsWith('devices')) {
          return _json({
            'devices': [
              {'name': 'Office', 'id': 'd1', 'is_active': true, 'is_restricted': false, 'type': 'Computer'},
              {'name': 'Locked', 'id': 'd2', 'is_restricted': true},
              {'name': 'Missing', 'id': null, 'is_restricted': false},
              {'name': 'Duplicate', 'id': 'd1', 'is_restricted': false},
              {'name': 'Unknown', 'id': 'd3'},
              {'name': 'Invalid', 'id': 'a&b', 'is_restricted': false},
            ],
          });
        }
        if (req.url.path.endsWith('search')) {
          expect(req.url.queryParameters, {'q': 'é & ?', 'limit': '10', 'type': 'track'});
          return _results(id);
        }
        expect(req.url.queryParameters, {'device_id': 'd1'});
        return http.Response('', 204);
      }),
    );
    addTearDown(session.close);
    final device = (await session.devices()).single;
    expect(device.active, isTrue);
    expect(device.name, 'Office');
    final track = (await session.search(' é & ? ')).single;
    expect(track.artist, 'Artíst');
    await expectLater(session.command('d2', SpotifyCommand.play), throwsA(SpotifyFailure.missing));
    await expectLater(session.command('d1', SpotifyCommand.play, track: second), throwsA(SpotifyFailure.unavailable));
    expect(sent, hasLength(2));
    await session.command('d1', SpotifyCommand.play, track: track.id);
    expect(jsonDecode(sent.last.body), {
      'uris': ['spotify:track:$id'],
    });
    for (final command in SpotifyCommand.values) {
      await session.command('d1', command);
      expect(sent.last.body, isEmpty);
      expect(sent.last.url.path, '/v1/me/player/${command.name}');
    }
    expect(sent.map((r) => r.method), ['GET', 'GET', 'PUT', 'PUT', 'PUT', 'POST', 'POST']);
  });

  test('a late search cannot restore results after a new query', () async {
    final slow = Completer<http.Response>();
    final session = SpotifyConnect(
      token,
      client: MockClient((r) async {
        if (r.url.path.endsWith('devices')) {
          return _json({
            'devices': [
              {'id': 'd', 'name': 'TV', 'is_restricted': false},
            ],
          });
        }
        return r.url.queryParameters['q'] == 'old' ? slow.future : _results(second);
      }),
    );
    addTearDown(session.close);
    await session.devices();
    final old = session.search('old');
    expect((await session.search('new')).single.id, second);
    slow.complete(_results(id));
    expect(await old, isEmpty);
    await expectLater(session.command('d', SpotifyCommand.play, track: id), throwsA(SpotifyFailure.unavailable));
  });

  test('invalid credentials never create a request', () {
    for (final invalid in ['', 'short', '$token\r\nInjected', 'example password']) {
      expect(() => SpotifyConnect(invalid), throwsA(SpotifyFailure.token));
    }
  });
  for (final entry in {
    301: SpotifyFailure.unavailable,
    401: SpotifyFailure.token,
    403: SpotifyFailure.denied,
    404: SpotifyFailure.missing,
    429: SpotifyFailure.limited,
    500: SpotifyFailure.unavailable,
    200: SpotifyFailure.unavailable,
  }.entries) {
    test('sanitizes HTTP ${entry.key} and malformed response errors', () async {
      int requests = 0;
      final session = SpotifyConnect(
        token,
        client: MockClient((_) async {
          requests++;
          return http.Response('private response $token', entry.key);
        }),
      );
      await expectLater(session.devices(), throwsA(entry.value));
      if (entry.key == 401) {
        await expectLater(session.devices(), throwsA(SpotifyFailure.token));
        expect(requests, 1);
      }
      session.close();
      await expectLater(session.devices(), throwsA(SpotifyFailure.token));
    });
  }
}
