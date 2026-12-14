import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/ng/tv/home/ng_home_cards.dart';

/// Hold OK on a card opens its menu (the Menu key does the same); a short OK selects once, on release.
void main() {
  Future<List<NgCardKey>> pumpCard(WidgetTester tester) async {
    final keys = <NgCardKey>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Focus(
          autofocus: true,
          onKeyEvent: (node, event) => ngHandleCardKey(event, (k) {
            keys.add(k);
            return true;
          }),
          child: const SizedBox.expand(),
        ),
      ),
    );
    await tester.pump();
    return keys;
  }

  testWidgets('a short OK selects once; a hold opens the menu and its release selects nothing', (tester) async {
    final keys = await pumpCard(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    expect(keys, [NgCardKey.select]);
    keys.clear();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.select);
    await tester.pump(const Duration(milliseconds: 700));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.select);
    expect(keys, [NgCardKey.menu]);
  });

  testWidgets('the Menu key opens the menu at once', (tester) async {
    final keys = await pumpCard(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
    expect(keys, [NgCardKey.menu]);
  });
}
