import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/games/romm/romm_capabilities.dart';
import 'package:plezy/games/romm/romm_client.dart';
import 'package:plezy/games/romm/romm_link.dart';
import 'package:plezy/games/romm/romm_models.dart';
import 'package:plezy/games/romm/romm_player_proxy.dart';
import 'package:plezy/games/romm/romm_stream_session.dart';

RommGame game({int id = 42, String hash = ''}) => RommGame(
  connectionId: 'library_0001',
  id: id,
  platformId: 1,
  name: 'Game',
  platform: 'gb',
  platformName: 'Game Boy',
  sha1: hash,
);

void main() {
  test('empty game links are rejected for the translated invalid-link path', () {
    expect(RommLink.parse(Uri.parse('')), isNull);
    expect(RommLink.parse(Uri.parse('not a game link')), isNull);
  });

  test('game handoffs bind an exact copy and reject credential fields', () {
    final hash = List.filled(40, 'a').join();
    final link = RommLink(Uri.parse('https://media.example/romm/'), 42, 'sha1:$hash', platform: 'gb');
    final parsed = RommLink.parse(link.uri)!;
    expect(parsed.matches(game(hash: hash)), isTrue);
    expect(parsed.matches(game(id: 43, hash: hash)), isFalse);
    expect(parsed.matches(game(hash: List.filled(40, 'b').join())), isFalse);
    for (final uri in [
      link.uri.replace(query: '${link.uri.query}&token=secret'),
      link.uri.replace(query: '${link.uri.query}&rom=43'),
      link.uri.replace(queryParameters: {...link.uri.queryParameters, 'server': 'https://user:secret@media.example/'}),
      link.uri.replace(fragment: 'anything'),
    ]) {
      expect(RommLink.parse(uri), isNull);
    }
  });

  test('catalog client confines bearer requests to the configured prefix', () {
    final client = RommClient(rommBaseUri('https://media.example/romm/api'), token: 'private-token');
    addTearDown(client.close);
    expect(client.uri('api/roms/42').path, '/romm/api/roms/42');
    expect(client.resource('/assets/cover.jpg').path, '/romm/assets/cover.jpg');
    for (final target in [
      'https://other.example/cover',
      'https://user:secret@media.example/romm/cover',
      '../secret',
      '/romm/%2e%2e/secret',
      '/romm/%252e%252e/secret',
      '/romm/cover%2f..%2f..%2fsecret',
      '/romm/cover%5csecret',
      '/romm/assets%2f..%2fsecret',
      '/romm/assets%5c..%5csecret',
    ]) {
      expect(() => client.resource(target), throwsA(isA<RommFailure>()));
    }
    expect(() => client.uri('api/%2e%2e/secret'), throwsA(isA<RommFailure>()));
    expect(client.resource('assets/My%20Game.jpg').pathSegments.last, 'My Game.jpg');
    expect(() => client.uri('https://other.example/rom'), throwsA(isA<RommFailure>()));
    client.close();
    expect(client.requireCurrent, throwsA(isA<RommFailure>()));
  });

  test('play requires a matching container, current server and room receiver', () {
    final caps = RommCapabilities(
      observedAt: DateTime.now(),
      streams: const [
        {'platform': 'gb', 'emulator': 'server1'},
        {'platform': 'other', 'emulator': 'server2'},
      ],
    );
    final route = caps.routes(game(), receiverAvailable: true).single;
    expect(route.serverEmulator, 'server1');
    expect(route.available, isTrue);
    expect(caps.routes(game(), receiverAvailable: false).single.available, isFalse);
    final cached = RommCapabilities.cached(caps.toJson());
    expect(cached.routes(game(), receiverAvailable: true).single.available, isFalse);
    expect(RommCapabilities(observedAt: DateTime.now()).routes(game(), receiverAvailable: true), isEmpty);
  });

  test('server disc choices are only available from the live game details', () {
    final hash = List.filled(40, 'a').join();
    final title = RommGame.fromJson('library_0001', {
      'id': 42,
      'platform_id': 1,
      'platform_slug': 'ps',
      'name': 'Test',
      'sha1_hash': hash,
      'files': [
        {'id': 1, 'file_name': 'Test.m3u'},
        {'id': 2, 'file_name': 'Test (Disc 2).cue'},
        {'id': 3, 'file_name': 'Test (Disc 1).cue'},
        {'id': 4, 'file_name': 'Test (Disc 1).bin'},
      ],
    });
    expect(title.discFiles.map((disc) => disc.id), [3, 2]);
    final json = title.toJson();
    expect(json, isNot(contains('files')));
    final cached = RommGame.fromJson(title.connectionId, json);
    expect(cached.discFiles, isEmpty);
    expect(cached.key, title.key);
    expect(cached.sha1, hash);
  });

  test('cached filters and stream choices cannot start a session', () {
    final caps = RommCapabilities(
      observedAt: DateTime.now(),
      platformVersions: const {'gb': 'mapped'},
      platforms: const [
        {'id': 1, 'name': 'Game Boy', 'ignored': 'unused'},
      ],
      streams: const [
        {
          'platform': 'mapped',
          'emulator': 'server1',
          'capabilities': {'max_slots': 1},
        },
        {
          'platform': 'mapped',
          'emulator': 'server1',
          'capabilities': {'max_slots': 1},
        },
      ],
    );
    expect(caps.routes(game(), receiverAvailable: true).single.available, isTrue);
    final data = caps.toJson();
    expect(data['platforms'], [
      {'id': 1, 'display_name': 'Game Boy'},
    ]);
    expect(jsonEncode(data), isNot(contains('max_slots')));
    final cached = RommCapabilities.cached(data);
    final choice = cached.routes(game(), receiverAvailable: true).single;
    expect(choice.serverEmulator, 'server1');
    expect(choice.reason, 'romm.refreshBeforePlay');
    expect(choice.available, isFalse);
    for (final flag in ['missing_from_fs', 'is_physical']) {
      final unavailable = RommGame.fromJson('library_0001', {...game().toJson(), flag: true});
      expect(caps.routes(unavailable, receiverAvailable: true), isEmpty);
    }
  });

  test('pairing asks for account, catalog and server save permissions', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      expect(request.uri.path, '/api/auth/device/init');
      final body = jsonDecode(await utf8.decoder.bind(request).join()) as Map<String, dynamic>;
      expect(
        body['requested_scopes'],
        unorderedEquals([
          'me.read',
          'roms.read',
          'roms.user.read',
          'roms.user.write',
          'assets.read',
          'assets.write',
          'platforms.read',
          'collections.read',
          'collections.write',
        ]),
      );
      request.response.headers.contentType = ContentType.json;
      request.response.write('{"device_code":"code"}');
      await request.response.close();
    });
    final client = RommClient(Uri.parse('http://127.0.0.1:${server.port}/'));
    addTearDown(client.close);
    expect(await client.startPairing('id', 'TV'), {'device_code': 'code'});
  });

  test('resuming a copy and saving on exit use the claimed server session only', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final requests = <String>[];
    const claim = '2026-12-01T12:00:00Z';
    const sessions = '/api/streaming/sessions';
    server.listen((request) async {
      final path = request.uri.path;
      requests.add('${request.method} $path');
      final body = await utf8.decoder.bind(request).join();
      if (path != sessions) {
        expect(request.uri.queryParameters['claimed_at'], claim);
      }
      if (path == sessions) {
        expect(jsonDecode(body), {'rom_id': 42, 'save_id': 7, 'multiplayer': false});
      } else if (path == '$sessions/gb/save-and-exit') {
        expect(request.uri.queryParameters['container'], 'slot-1');
        expect(jsonDecode(body), {'wait': true, 'slot': 0});
      }
      final reply = switch (path) {
        sessions => {'platform': 'gb', 'container': 'slot-1', 'claimed_at': claim},
        '$sessions/gb/status' => {'status': 'active', 'host': '/room/1'},
        '$sessions/gb/heartbeat' => {'status': 'active'},
        '$sessions/gb/save-and-exit' => {'saved': true, 'released': true},
        _ => {'status': 'unknown'},
      };
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode(reply));
      await request.response.close();
    });
    final api = RommClient(Uri.parse('http://127.0.0.1:${server.port}/'));
    addTearDown(api.close);
    final stream = RommStreamSession(api, () => true);
    addTearDown(stream.dispose);
    await stream.start(game(), saveId: 7);
    expect(stream.room, api.base.resolve('/room/1'));
    await stream.finish();
    expect(stream.active, isFalse);
    expect(requests, [
      'POST $sessions',
      'GET $sessions/gb/status',
      'POST $sessions/gb/heartbeat',
      'POST $sessions/gb/save-and-exit',
    ]);
  });

  test('stream room opens once and only receives its own session cookies', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final cookies = <String?>[];
    server.listen((request) async {
      expect(request.headers.value('authorization'), isNull);
      cookies.add(request.headers.value('cookie'));
      request.response.cookies.add(Cookie('room', 'id'));
      request.response.write('stream');
      await request.response.close();
    });
    final proxy = await RommPlayerProxy.start(
      upstream: Uri.parse('http://127.0.0.1:${server.port}/'),
      current: () => true,
    );
    addTearDown(proxy.close);
    final browser = HttpClient();
    addTearDown(() => browser.close(force: true));
    final start = proxy.bootstrap('/room');
    final first = await browser.getUrl(start);
    first.followRedirects = false;
    final session = await first.close();
    expect(session.statusCode, HttpStatus.seeOther);
    final cookie = session.cookies.single;
    await session.drain<void>();
    for (final path in ['/room', '/control']) {
      final request = await browser.getUrl(proxy.origin.resolve(path));
      request.cookies.add(cookie);
      request.headers.set('authorization', 'Bearer unrelated');
      expect(await utf8.decoder.bind(await request.close()).join(), 'stream');
    }
    expect(cookies, [null, 'room=id']);
    final replay = await (await browser.getUrl(start)).close();
    expect(replay.statusCode, HttpStatus.forbidden);
    await replay.drain<void>();
  });
}
