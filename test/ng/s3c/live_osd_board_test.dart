import 'package:flutter/material.dart';
import 'package:plezy/focus/input_mode_tracker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/ng/core/player/ng_player_model.dart';
import 'package:plezy/ng/tv/player/ng_live_osd.dart';
import 'package:plezy/ng/tv/player/ng_player_osd.dart';

import '../kit/kit_board.dart' show loadNgFonts;
import 'player_fixtures.dart';
import 's3c_board.dart';

class _Live implements NgLiveCommands {
  final List<String> calls = [];

  @override
  void zap(int delta) => calls.add('zap $delta');

  @override
  void pickChannel() => calls.add('pick');

  @override
  void seekBy(int seconds) => calls.add('seek $seconds');

  @override
  void jumpToLive() => calls.add('live');

  @override
  void toggleRecording() => calls.add('record');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadNgFonts);

  testWidgets('Live TV overlay with the guide, the stream held; golden', (tester) async {
    final commands = FakePlayerCommands();
    final live = _Live();
    final state = ValueNotifier<NgPlayerState>(
      NgPlayerState(
        title: 'BBC One',
        playing: true,
        live: NgLiveInfo(
          channelName: 'BBC One',
          channelNumber: '101',
          programTitle: 'The Late Show',
          programDetail: 'S2 E4 · The Guest',
          start: DateTime(2026, 12, 10, 20, 30),
          end: DateTime(2026, 12, 10, 21, 30),
          canZap: true,
          canPick: true,
          canTimeshift: true,
          canRecord: true,
          canJumpToLive: true,
        ),
      ),
    );
    commands.state = state;
    await BoardArt.prepare(tester, [avatarArt]);
    await pumpCanvas(
      tester,
      Stack(
        fit: StackFit.expand,
        children: [
          playerFrame(avatarArt),
          NgLiveOsd(state: state, commands: commands, live: live, now: () => DateTime(2026, 12, 10, 20, 58)),
        ],
      ),
      canvas: tvCanvas,
      golden: true,
    );
    await tester.sendKeyDownEvent(LogicalKeyboardKey.select);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.select);
    await tester.pump(const Duration(milliseconds: 400));
    await expectCanvas('ply-08-live-1200');
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('Watch Together without control: the overlay shows, play and seeking are off, Back still leaves', (
    tester,
  ) async {
    final commands = FakePlayerCommands();
    final state = ValueNotifier<NgPlayerState>(
      NgPlayerState(
        title: 'Movie',
        playing: true,
        duration: const Duration(minutes: 90),
        position: const Duration(minutes: 10),
        locked: true,
        notice: 'The host controls playback',
      ),
    );
    commands.state = state;
    await pumpCanvas(
      tester,
      NgPlayerOsd(state: state, commands: commands),
      canvas: tvCanvas,
    );
    Future<void> press(LogicalKeyboardKey key) async {
      await tester.sendKeyDownEvent(key);
      await tester.pump();
      await tester.sendKeyUpEvent(key);
      await tester.pump(const Duration(milliseconds: 100));
    }

    await press(LogicalKeyboardKey.arrowRight);
    await tester.pump(const Duration(seconds: 1));
    await press(LogicalKeyboardKey.mediaPlayPause);
    expect(commands.calls, isEmpty, reason: 'no seek, no play/pause');
    expect(find.text('The host controls playback'), findsOneWidget);
    await press(LogicalKeyboardKey.select);
    await press(LogicalKeyboardKey.select);
    expect(commands.calls, isEmpty, reason: 'OK on a disabled Play does nothing');
    await press(LogicalKeyboardKey.escape);
    await press(LogicalKeyboardKey.escape);
    expect(commands.calls, ['exit']);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('system Back while seeking cancels the seek (nothing is committed), then hides, then leaves', (
    tester,
  ) async {
    final commands = FakePlayerCommands();
    final state = ValueNotifier<NgPlayerState>(
      NgPlayerState(
        title: 'Movie',
        playing: true,
        duration: const Duration(minutes: 90),
        position: const Duration(minutes: 10),
      ),
    );
    commands.state = state;
    await pumpCanvas(
      tester,
      InputModeTracker(
        child: NgPlayerOsd(state: state, commands: commands),
      ),
      canvas: tvCanvas,
    );
    await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(seconds: 2));
    expect(commands.calls, isNot(contains('seekTo')), reason: 'cancelled, not committed');
    expect(commands.calls.where((c) => c.startsWith('seek')), isEmpty);
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(commands.calls, ['exit'], reason: 'the next Back leaves');
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  });
}
