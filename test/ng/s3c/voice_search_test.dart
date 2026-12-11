import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/ng/core/memory/ng_memory_store.dart';
import 'package:plezy/ng/tv/focus/ng_focus_key.dart';
import 'package:plezy/ng/tv/focus/ng_focus_scope.dart';
import 'package:plezy/ng/tv/search/ng_search_keyboard.dart';
import 'package:plezy/ng/tv/search/ng_voice_search.dart';
import 'package:plezy/ng/tv/theme/ng_tokens.dart';

import '../kit/kit_board.dart' show loadNgFonts;
import 's3c_board.dart';

/// D8b: Voice in the search keyboard asks Android's recognizer only when pressed, searches for the phrase it
/// returns, and says plainly when the device has no speech recognition.

class _FakeVoice extends NgVoiceSearch {
  _FakeVoice({this.available = true, this.phrase});

  final bool available;
  final String? phrase;
  int listened = 0;

  @override
  Future<bool> isAvailable() async => available;

  @override
  Future<String?> listen() async {
    listened++;
    return phrase;
  }
}

final _keys = NgSearchKeyboardKeys(NgFocusKey('voice-test').child('keyboard'));

Widget _page(List<String> picked) => Scaffold(
  backgroundColor: NgTokens.tv.base,
  body: NgFocusScope(
    memory: NgRouteMemory(),
    child: Builder(
      builder: (context) => Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 318,
          child: NgSearchKeyboard(
            keys: _keys,
            title: t.ng.searchEverything,
            text: '',
            recents: const [],
            onType: (_) {},
            onDelete: () {},
            onClear: () {},
            onPickRecent: picked.add,
            onExitRight: () {},
          ),
        ),
      ),
    ),
  ),
);

Future<void> _pressVoice(WidgetTester tester) async {
  await tester.pump();
  final context = tester.element(find.byType(NgSearchKeyboard));
  NgFocusScope.maybeOf(context)!.focus(_keys.voice);
  await tester.pump();
  await tester.sendKeyEvent(LogicalKeyboardKey.select);
  await tester.pump();
  await tester.pump();
}

void main() {
  setUpAll(() async {
    LocaleSettings.setLocaleSync(AppLocale.en);
    await loadNgFonts();
  });
  tearDown(() => NgVoiceSearch.instance = const NgVoiceSearch());

  testWidgets('what the recognizer hears becomes the search', (tester) async {
    final voice = _FakeVoice(phrase: 'ted lasso');
    NgVoiceSearch.instance = voice;
    final picked = <String>[];
    await pumpCanvas(tester, _page(picked), canvas: tvCanvas);
    await _pressVoice(tester);
    expect(voice.listened, 1);
    expect(picked, ['ted lasso']);
  });

  testWidgets('a cancelled recognizer changes nothing', (tester) async {
    final voice = _FakeVoice();
    NgVoiceSearch.instance = voice;
    final picked = <String>[];
    await pumpCanvas(tester, _page(picked), canvas: tvCanvas);
    await _pressVoice(tester);
    expect(voice.listened, 1);
    expect(picked, isEmpty);
  });

  testWidgets('no speech recognition on the device: says so plainly and does not listen', (tester) async {
    final voice = _FakeVoice(available: false, phrase: 'x');
    NgVoiceSearch.instance = voice;
    final picked = <String>[];
    await pumpCanvas(tester, _page(picked), canvas: tvCanvas);
    await _pressVoice(tester);
    expect(voice.listened, 0);
    expect(picked, isEmpty);
    expect(find.text("Voice search isn't available on this device"), findsOneWidget);
  });
}
