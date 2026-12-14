import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/ng/tv/kit/ng_buttons.dart';
import 'package:plezy/ng/tv/kit/ng_pressable.dart';
import 'package:plezy/ng/tv/kit/ng_rows.dart';

import '../harness/ng_tv_harness.dart';

/// B36 polish: a long Audio & subtitles value ends in an ellipsis inside the pill; a row's value on the white focus
/// row is drawn in ink.
void main() {
  ringTests();
  testWidgets('a pill value past its cap ends in an ellipsis and the pill keeps its width', (tester) async {
    await pumpNgTv(
      tester,
      const Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: NgPill(
            label: 'Audio & subtitles',
            detail: 'English · Spanish · German · French · Italian · Off',
            detailMaxWidth: 150,
            onPressed: _noop,
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull, reason: 'no overflow stripe');
    final value = tester.widget<Text>(find.textContaining('English'));
    expect(value.overflow, TextOverflow.ellipsis);
    expect(tester.getSize(find.textContaining('English')).width, lessThanOrEqualTo(150));
  });

  testWidgets('a short pill value is not cut', (tester) async {
    await pumpNgTv(
      tester,
      const Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: NgPill(label: 'Audio & subtitles', detail: 'English · Off', detailMaxWidth: 150, onPressed: _noop),
        ),
      ),
    );
    final box = tester.getSize(find.text('English · Off'));
    final text = tester.renderObject<RenderBox>(find.text('English · Off'));
    expect(text.size.width, box.width);
    expect(box.width, lessThan(150));
  });

  testWidgets('a row value on the white focus row is ink, not light grey', (tester) async {
    await pumpNgTv(
      tester,
      Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 320,
            child: NgRow(
              label: 'Sort',
              autofocus: true,
              end: NgRowEnd.value('Audience Rating', chevron: false),
              onPressed: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final value = tester.widget<Text>(find.text('Audience Rating'));
    final color = value.style!.color!;
    expect(color.computeLuminance(), lessThan(0.05), reason: 'dark on the white row');
    expect(color.a, greaterThan(0.75), reason: 'and strong enough to read');
  });
}

void _noop() {}

/// 12-12 device: the Wildwood page opened from a card menu showed no focus ring although its tile held focus
/// (uiautomator: focused). The tiles had been remounted around the same FocusNode, so the new part never heard a
/// focus change and drew itself at rest.
void ringTests() {
  testWidgets('a part remounted over a node that holds focus draws the ring at once', (tester) async {
    final node = FocusNode(debugLabel: 'tile');
    addTearDown(node.dispose);
    Widget part() => NgPressable(
      focusNode: node,
      autofocus: true,
      onPressed: () {},
      builder: (context, state) => Text(state.focused ? 'ringed' : 'rest', textDirection: TextDirection.ltr),
    );
    await tester.pumpWidget(Align(alignment: Alignment.topLeft, child: part()));
    await tester.pump();
    expect(find.text('ringed'), findsOneWidget, reason: 'it took focus on its first frame');
    // The page re-lays out its tiles: same part, same node, a different place in the tree.
    await tester.pumpWidget(
      Align(
        alignment: Alignment.topLeft,
        child: Padding(padding: const EdgeInsets.all(2), child: part()),
      ),
    );
    await tester.pump();
    expect(node.hasFocus, isTrue);
    expect(find.text('ringed'), findsOneWidget, reason: 'and still shows it after the move');
  });
}
