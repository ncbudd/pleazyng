import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/mpv/mpv.dart';
import 'package:plezy/navigation/ui_hooks.dart';
import 'package:plezy/ng/tv/onboarding/ng_onb_routes.dart';
import 'package:plezy/widgets/video_controls/widgets/sync_offset_control.dart';

import '../../test_helpers/theme.dart';
import '../kit/kit_board.dart' show loadNgFonts;
import 's3c_board.dart';

/// The Subtitle / Audio timing card: the offset slider plus every action, in the NG frame.

class _TimingPlayer implements Player, SubtitleAdvanceCapability {
  _TimingPlayer(this.writes);

  final List<String> writes;

  @override
  bool get supportsSubtitleAdvance => true;

  @override
  PlayerState get state => PlayerState();

  @override
  bool get supportsSubtitleStepSync => true;

  @override
  Future<void> setProperty(String name, String value) async => writes.add('$name=$value');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadNgFonts);
  setUp(() {
    LocaleSettings.setLocaleSync(AppLocale.en);
    UiHooks.tvScreens = ngTvScreens;
  });
  tearDown(() => UiHooks.tvScreens = null);

  testWidgets('timing card keeps every option and steps the offset with the remote; golden', (tester) async {
    final writes = <String>[];
    final saved = <int>[];
    await pumpCanvas(
      tester,
      Theme(
        data: ThemeData(brightness: Brightness.dark, extensions: const [testMonoTokens]),
        child: ColoredBox(
          color: const Color(0xFF14110F),
          child: Scaffold(
            backgroundColor: Colors.transparent,
            body: Align(
              alignment: Alignment.centerRight,
              child: SyncOffsetControl(
                player: _TimingPlayer(writes),
                propertyName: 'sub-delay',
                initialOffset: 250,
                initialSubtitleRate: 1.0,
                onSubtitleRateChanged: (_) async {},
                onOffsetChanged: (offset) async => saved.add(offset),
              ),
            ),
          ),
        ),
      ),
      canvas: tvCanvas,
      golden: true,
    );
    await tester.pump();
    await expectCanvas('ply-timing-card-1200');
    expect(find.text('Subtitle timing'), findsOneWidget);
    expect(find.textContaining('250'), findsWidgets);
    expect(find.text('Previous subtitle cue'), findsOneWidget);
    expect(find.text('Next subtitle cue'), findsOneWidget);
    expect(find.text('Type an exact value'), findsOneWidget);
    expect(find.text('Reset'), findsOneWidget);

    // The slider holds the remote when the card opens; Left steps 50 ms earlier with no OK first.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(writes, contains('sub-delay=0.2'));
    expect(saved, contains(200));
  });

  testWidgets('audio timing steps with Left and Right at once, 10 ms a press, with the audio name as its title', (
    tester,
  ) async {
    final writes = <String>[];
    await pumpCanvas(
      tester,
      Theme(
        data: ThemeData(brightness: Brightness.dark, extensions: const [testMonoTokens]),
        child: ColoredBox(
          color: const Color(0xFF14110F),
          child: Scaffold(
            backgroundColor: Colors.transparent,
            body: SyncOffsetControl(
              player: _TimingPlayer(writes),
              propertyName: 'audio-delay',
              initialOffset: 0,
              onOffsetChanged: (_) async {},
            ),
          ),
        ),
      ),
      canvas: tvCanvas,
    );
    await tester.pump();
    expect(find.text('Audio timing'), findsOneWidget);
    expect(find.text('Previous subtitle cue'), findsNothing, reason: 'cue stepping is for subtitles');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(writes, contains('audio-delay=0.01'));
  });
}
