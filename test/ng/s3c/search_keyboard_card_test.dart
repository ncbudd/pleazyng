import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/ng/core/memory/ng_memory_store.dart';
import 'package:plezy/ng/tv/focus/ng_focus_key.dart';
import 'package:plezy/ng/tv/focus/ng_focus_scope.dart';
import 'package:plezy/ng/tv/search/ng_search_keyboard.dart';
import 'package:plezy/ng/tv/theme/ng_tokens.dart';

import '../kit/kit_board.dart' show loadNgFonts;
import 's3c_board.dart';

/// G13: the keyboard card wraps its content: it ends on the last row of keys, or 14 under the last recent search.

Widget _card(List<String> recents) => Scaffold(backgroundColor: NgTokens.tv.base, body: _inner(recents));

Widget _inner(List<String> recents) => NgFocusScope(
  memory: NgRouteMemory(),
  child: Padding(
    padding: const EdgeInsets.fromLTRB(92, 14, 0, 0),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 318,
        child: NgSearchKeyboard(
          keys: NgSearchKeyboardKeys(NgFocusKey('card-test').child('keyboard')),
          title: t.ng.searchEverything,
          text: 'avat',
          recents: recents,
          onType: (_) {},
          onDelete: () {},
          onClear: () {},
          onPickRecent: (_) {},
          onExitRight: () {},
        ),
      ),
    ),
  ),
);

void main() {
  setUpAll(() async {
    LocaleSettings.setLocaleSync(AppLocale.en);
    await loadNgFonts();
  });

  testWidgets('no recents: the card ends under the action keys; golden', (tester) async {
    await pumpCanvas(tester, _card(const []), canvas: tvCanvas, golden: true);
    final panel = tester.getRect(find.byKey(const ValueKey('ng-search-panel')));
    expect(panel.height / 2, closeTo(397, 0.5));
    await expectCanvas('s3c-search-keyboard-card-1200');
  });

  testWidgets('three recents: the card ends 14 under the last one, as on the board', (tester) async {
    await pumpCanvas(tester, _card(const ['dragon', 'ted lasso', 'hans zimmer']), canvas: boardCanvas);
    final panel = tester.getRect(find.byKey(const ValueKey('ng-search-panel')));
    expect(panel.height / 2, closeTo(518, 0.5));
    expect(NgTokens.tv.keyboardSurface, isNotNull);
  });
}
