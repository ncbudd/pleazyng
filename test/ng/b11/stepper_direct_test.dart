import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/ng/tv/kit/ng_rows.dart';

/// A settings stepper steps at once with Left and Right, OK cycles, and the value stays drawn while it is focused.
void main() {
  testWidgets('Left and Right step, OK cycles, the value text is on screen when focused', (tester) async {
    var index = 1;
    late StateSetter set;
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: StatefulBuilder(
            builder: (context, setState) {
              set = setState;
              return NgStepperRow(
                label: 'Skip forward',
                index: index,
                count: 3,
                directKeys: true,
                autofocus: true,
                valueLabel: (i) => '${(i + 1) * 10} s',
                onChanged: (i) => set(() => index = i),
              );
            },
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('20 s'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(index, 2);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(index, 0);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect(index, 1);
    // The focused row is white: the value is drawn in ink, not white on white.
    final text = tester.widget<Text>(find.text('20 s'));
    expect(text.style!.color!.computeLuminance(), lessThan(.2));
  });
}
