import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/focus/back_press.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/ng/tv/detail/ng_synopsis.dart';
import 'package:plezy/ng/tv/kit/ng_kit_theme.dart';

import '../kit/kit_board.dart' show loadNgFonts;
import '../s3c/s3c_board.dart';

const _short = 'A short line of text.';
final _long = List.filled(40, 'A synopsis that keeps going and going over many lines of text.').join(' ');

final _style = NgKit.text(12.5, 18, const Color(0xFFFFFFFF));

Widget _host(String text, FocusNode node) => Scaffold(
  body: Align(
    alignment: Alignment.topLeft,
    child: Padding(
      padding: const EdgeInsets.all(40),
      child: NgSynopsis(text: text, width: 500, style: _style, focusNode: node),
    ),
  ),
);

void main() {
  setUpAll(() async {
    await loadNgFonts();
    LocaleSettings.setLocaleSync(AppLocale.en);
  });

  testWidgets('a synopsis that fits is plain text: not a focus stop', (tester) async {
    final node = FocusNode();
    addTearDown(node.dispose);
    await pumpCanvas(tester, _host(_short, node));
    expect(NgSynopsis.isTruncated(_short, _style, 500, 3), isFalse);
    expect(node.canRequestFocus, isFalse);
    node.requestFocus();
    await tester.pump();
    expect(node.hasFocus, isFalse);
  });

  testWidgets('a truncated synopsis is a stop; OK opens it and the system Back closes only the panel', (tester) async {
    final node = FocusNode();
    addTearDown(node.dispose);
    await pumpCanvas(
      tester,
      Navigator(
        onGenerateRoute: (_) => MaterialPageRoute<void>(builder: (_) => _host(_long, node)),
      ),
    );
    expect(NgSynopsis.isTruncated(_long, _style, 500, 3), isTrue);
    expect(node.canRequestFocus, isTrue);
    node.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('ng-synopsis-panel')), findsOneWidget);

    // The platform Back (not the key) closes the panel and leaves the page.
    expect(SystemBackIntent.dispatch(), isTrue);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('ng-synopsis-panel')), findsNothing);
    expect(find.byType(NgSynopsis), findsOneWidget);
  });
}
