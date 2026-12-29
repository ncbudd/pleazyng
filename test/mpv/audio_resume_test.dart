import 'dart:io' show Platform;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/mpv/player/player_native.dart';

import '../test_helpers/mock_player_channels.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('ALSA refills only on older engines and waits for the current source to restart', () async {
    final commands = <Object?>[];
    await withMockPlayerChannels(
      methodChannelName: 'com.plezy/mpv_player',
      eventChannelName: 'com.plezy/mpv_player/events',
      methodHandler: (call) async {
        if (call.method == 'initialize') return true;
        final args = call.arguments;
        if (args is Map) {
          if (call.method == 'observeProperty' && args['name'] == 'ao-pause-replay') {
            throw PlatformException(code: 'PROPERTY_NOT_FOUND');
          }
          if (call.method == 'setProperty' && args['name'] == 'pause') commands.add(args['value']);
          if (call.method == 'command') commands.add(args['args']);
        }
        return null;
      },
      testBody: () async {
        final player = PlayerNative();
        try {
          await player.setProperty('volume', '100');
          player.handlePlayerEvent('start-file', {'sourceId': 42});
          player.handlePlayerEvent('playback-restart', {'sourceId': 42});
          player.handlePropertyChange('time-pos', 12.5, sourceId: 42);
          player.handlePropertyChange('pause', false);
          player.handlePropertyChange('seekable', true);
          player.handlePropertyChange('current-ao', 'alsa');
          commands.clear();
          await player.pause();
          final playing = player.play();
          player.handlePlayerEvent('playback-restart', {'sourceId': 41});
          await Future<void>.delayed(Duration.zero);
          expect(commands, [
            'yes',
            ['seek', '0', 'relative+exact'],
          ]);
          player.handlePlayerEvent('playback-restart', {'sourceId': 42});
          await playing;
          expect(commands.last, 'no');

          commands.clear();
          player.handlePropertyChange('ao-pause-replay', true);
          await player.pause();
          await player.play();
          expect(commands, ['yes', 'no']);

          commands.clear();
          // A new device has no retained queue, even on the new engine.
          await player.pause();
          player.handlePropertyChange('audio-device', 'alsa/hdmi');
          player.handlePropertyChange('audio-device', 'alsa/hdmi');
          final resuming = player.play();
          await player.playOrPause();
          player.handlePlayerEvent('playback-restart', {'sourceId': 42});
          await resuming;
          expect(commands, [
            'yes',
            ['seek', '0', 'relative+exact'],
            'yes',
          ]);
          await player.play();
          expect(commands.last, 'no');

          commands.clear();
          player.handlePropertyChange('ao-pause-replay', false);
          player.handlePropertyChange('seekable', false);
          await player.pause();
          await player.play();
          expect(commands, ['yes', 'no']);
        } finally {
          await player.dispose();
        }
      },
    );
  }, skip: !Platform.isLinux);
}
