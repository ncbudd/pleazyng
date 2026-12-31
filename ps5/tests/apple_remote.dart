import 'dart:async';

import 'package:plezy/services/music/apple_music_remote.dart';

Future<void> main() async {
  final result = Completer<List<String>>();
  final actions = <String>[];
  var allowed = true;
  final service = AppleMusicRemote<String>(
    search: (term) => result.future,
    describe: (track) => {'title': track},
    play: (tracks, index) async {
      actions.add(tracks[index]);
    },
    command: (value) async {
      actions.add(value);
    },
    state: () => {'playing': true},
  );
  Future<Map<String, dynamic>?> run(int id, String action, {int revision = 1}) => service.handle({
    'version': 1,
    'id': id,
    'action': action,
    'term': 'Test',
    'index': 0,
    'revision': revision,
  }, () => allowed);
  final pending = run(1, 'search');
  assert((await run(2, 'play'))?['error'] == 'busy');
  result.complete(['Synthetic fixture']);
  assert((await pending)?['results'].length == 1);
  assert((await run(3, 'play', revision: 99))?['error'] == 'expired');
  assert((await run(4, 'play'))?['playing'] == true);
  await run(5, 'next');
  await run(6, 'stop');
  assert((await run(7, 'toggle'))?['error'] == 'unavailable');
  allowed = false;
  assert(await run(8, 'play') == null);
  assert(actions.join(',') == 'Synthetic fixture,next,stop');
}
