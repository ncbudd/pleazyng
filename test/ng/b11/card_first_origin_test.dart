import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/ng/tv/widgets/ng_surfaces.dart';

void main() {
  Alignment originAt(WidgetTester tester, Key key) => tester.widget<AnimatedScale>(
    find.descendant(of: find.byKey(key), matching: find.byType(AnimatedScale)),
  ).alignment;

  testWidgets('a card at the content left edge grows from its leading edge; others from the centre', (tester) async {
    const first = Key('first');
    const second = Key('second');
    Widget app() => MaterialApp(
      home: Align(
        alignment: Alignment.topLeft,
        child: Row(
          children: [
            const SizedBox(width: 104),
            NgCardFrame(key: first, size: const Size(100, 150), radius: 8, focused: true, child: const SizedBox()),
            const SizedBox(width: 400),
            NgCardFrame(key: second, size: const Size(100, 150), radius: 8, focused: true, child: const SizedBox()),
          ],
        ),
      ),
    );
    await tester.pumpWidget(app());
    await tester.pumpWidget(app());
    expect(originAt(tester, first), Alignment.centerLeft);
    expect(originAt(tester, second), Alignment.center);
  });
}
