import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/ng/tv/kit/ng_buttons.dart';
import 'package:plezy/ng/tv/kit/ng_capsule.dart';
import 'package:plezy/ng/tv/kit/ng_kit_theme.dart';
import 'package:plezy/ng/tv/kit/ng_rows.dart';

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: Center(child: SizedBox(width: 300, child: child)),
);

Color? _fillOf(WidgetTester tester, Finder within) {
  for (final box in tester.widgetList<DecoratedBox>(find.descendant(of: within, matching: find.byType(DecoratedBox)))) {
    final d = box.decoration;
    if (d is ShapeDecoration && d.color != null) return d.color;
    if (d is BoxDecoration && d.color != null) return d.color;
  }
  return null;
}

void main() {
  testWidgets('S5 row: focus alone turns it white with ink text, no ring; the chosen row is a quiet tint', (tester) async {
    await tester.pumpWidget(_host(const NgRowView(label: 'Skip intro', state: NgPartState.focus, caption: 'Ask')));
    expect(_fillOf(tester, find.byType(NgRowView)), NgCapsule.focusFill);
    final label = tester.widget<Text>(find.text('Skip intro'));
    expect(label.style?.color, NgCapsule.ink);

    await tester.pumpWidget(_host(const NgRowView(label: 'Skip intro', current: true)));
    expect(_fillOf(tester, find.byType(NgRowView)), const Color(0x0FFFFFFF));

    await tester.pumpWidget(_host(const NgRowView(label: 'Skip intro')));
    expect(_fillOf(tester, find.byType(NgRowView)), isNull);
  });

  testWidgets('S5 settings rows rest as outlined cards; focus still turns them white', (tester) async {
    await tester.pumpWidget(_host(const NgRowCards(child: NgRowView(label: 'Skip intro', caption: 'Ask'))));
    expect(_fillOf(tester, find.byType(NgRowView)), const Color(0x0AFFFFFF));
    await tester.pumpWidget(
      _host(const NgRowCards(child: NgRowView(label: 'Skip intro', caption: 'Ask', state: NgPartState.focus))),
    );
    expect(_fillOf(tester, find.byType(NgRowView)), NgCapsule.focusFill);
  });

  testWidgets('S5 icon button: a rounded rectangle, white with an ink glyph on focus, no label under it', (tester) async {
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: NgIconButtonView(icon: 'play', name: 'Play', state: NgPartState.focus, size: 34, width: 46),
        ),
      ),
    );
    expect(tester.getSize(find.byType(NgCapsule)), const Size(46, 34));
    expect(_fillOf(tester, find.byType(NgCapsule)), NgCapsule.focusFill);
    expect(find.text('Play'), findsNothing);
  });
}
