import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/mpv/models.dart';
import 'package:plezy/mpv/player/dolby_vision_base_layer.dart';
import 'package:plezy/mpv/player/platform/player_android.dart';
import 'package:plezy/mpv/player/player_native.dart';
import 'package:plezy/services/settings_service.dart';

import '../test_helpers/mock_player_channels.dart';
import '../test_helpers/prefs.dart';

class _DesktopPlayer extends PlayerNative {
  _DesktopPlayer(this.paired) : super(listenToNativeEvents: false);

  final bool paired;
  bool rejectFilter = false;
  final changes = <String>[];

  @override
  Future<String?> getProperty(String name) async => name == 'dv-base-layer-only' && paired ? 'no' : null;

  @override
  Future<void> setProperty(String name, String value) async {
    changes.add('$name=$value');
  }

  @override
  Future<void> command(List<String> args) async {
    changes.add(args.join(' '));
    if (rejectFilter && args[1] == 'add') throw StateError('filter rejected');
  }
}

Future<bool?> _androidPaired({bool companion = false}) async {
  final channel = companion ? 'com.plezy/exo_player/workspace' : 'com.plezy/exo_player';
  bool? paired;
  await withMockPlayerChannels(
    methodChannelName: channel,
    eventChannelName: '$channel/events',
    methodHandler: (call) async {
      if (call.method != 'initialize') return null;
      paired = (call.arguments as Map)['experimentalDolbyVision'] as bool?;
      return true;
    },
    testBody: () async {
      final player = PlayerAndroid(companionSession: companion);
      try {
        await player.open(const Media('https://example.test/movie.mkv'), play: false);
      } finally {
        await player.dispose();
      }
    },
  );
  return paired;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    await SettingsService.getInstance();
  });

  test('Android paired playback follows both persisted switches and the main video slot', () async {
    final settings = SettingsService.instance;
    expect(await _androidPaired(), isTrue);
    expect(await _androidPaired(companion: true), isFalse);
    await settings.write(SettingsService.experimentalDolbyVision, false);
    expect(await _androidPaired(), isFalse);
    await settings.write(SettingsService.experimentalDolbyVision, true);
    await settings.write(SettingsService.disableDolbyVision, true);
    expect(await _androidPaired(), isFalse);
  });

  if (!Platform.isLinux && !Platform.isWindows) return;
  test('paired desktop recovery disables stream pairing and EL inheritance together', () async {
    final player = _DesktopPlayer(true);
    addTearDown(player.dispose);
    await setNativeDolbyVisionBaseLayer(player, true, wasActive: false);
    await setNativeDolbyVisionBaseLayer(player, false, wasActive: true);
    expect(player.changes, [
      if (Platform.isWindows) 'pleazyng-dv-base-layer-only=yes',
      'dv-base-layer-only=yes',
      'vf add @pleazy-dv-base:format=dolbyvision=no:enhancement-layer=no',
      if (Platform.isWindows) 'pleazyng-dv-base-layer-only=no',
      'dv-base-layer-only=no',
      'vf remove @pleazy-dv-base',
    ]);
  });

  test('failed filter rolls back pairing and preserves the original error', () async {
    final player = _DesktopPlayer(true)..rejectFilter = true;
    addTearDown(player.dispose);
    await expectLater(setNativeDolbyVisionBaseLayer(player, true, wasActive: false), throwsStateError);
    expect(
      player.changes,
      containsAllInOrder(['dv-base-layer-only=yes', 'dv-base-layer-only=no', 'vf remove @pleazy-dv-base']),
    );
    if (Platform.isWindows) expect(player.changes.last, 'pleazyng-dv-base-layer-only=no');
  });

  test('legacy cores retain the standard format filter', () async {
    final player = _DesktopPlayer(false);
    addTearDown(player.dispose);
    await setNativeDolbyVisionBaseLayer(player, true, wasActive: false);
    expect(player.changes.last, 'vf add @pleazy-dv-base:format=dolbyvision=no');
    expect(player.changes, isNot(contains('dv-base-layer-only=yes')));
  });
}
