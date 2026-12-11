import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/ng/core/player/ng_player_model.dart';
import 'package:plezy/ng/tv/player/ng_live_osd.dart';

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
}
