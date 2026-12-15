import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/focus/card_focus_scope.dart';
import 'package:plezy/utils/platform_detector.dart';

void main() {
  testWidgets('desktop hover frames artwork without moving it or stealing keyboard focus', (tester) async {
    PlatformDetector.debugSetIsDesktopOSOverride(true);
    addTearDown(() => PlatformDetector.debugSetIsDesktopOSOverride(null));
    const poster = Key('poster');
    await tester.pumpWidget(
      const MaterialApp(
        home: Center(
          child: CardFocusBorder(child: SizedBox(key: poster, width: 100, height: 150)),
        ),
      ),
    );
    final bounds = tester.getRect(find.byKey(poster));
    final focus = FocusManager.instance.primaryFocus;
    Color edge() {
      final frame = find.descendant(of: find.byType(CardFocusBorder), matching: find.byType(AnimatedContainer));
      final decoration = tester.widget<AnimatedContainer>(frame).foregroundDecoration! as BoxDecoration;
      return decoration.border!.top.color;
    }

    expect(edge(), Colors.transparent);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(bounds.center);
    await tester.pumpAndSettle();
    expect(edge(), Theme.of(tester.element(find.byKey(poster))).colorScheme.primary);
    expect(tester.getRect(find.byKey(poster)), bounds);
    expect(FocusManager.instance.primaryFocus, focus);
    await mouse.moveTo(Offset.zero);
    await tester.pumpAndSettle();
    expect(edge(), Colors.transparent);
  });
}
