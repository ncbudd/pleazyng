import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:plezy/widgets/media_scroll_behavior.dart';

void main() {
  Future<ScrollController> row(WidgetTester tester, {int count = 12, bool reverse = false}) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        scrollBehavior: const MediaScrollBehavior(),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 400,
              height: 120,
              child: ListView.builder(
                controller: controller,
                scrollDirection: Axis.horizontal,
                reverse: reverse,
                itemExtent: 100,
                itemCount: count,
                itemBuilder: (_, i) => Center(child: Text('Card $i')),
              ),
            ),
          ),
        ),
      ),
    );
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: tester.getCenter(find.byType(ListView)));
    await tester.pumpAndSettle();
    return controller;
  }

  for (final reverse in [false, true]) {
    testWidgets('hover arrows page to both ends of a horizontal list (reverse $reverse)', (tester) async {
      final scroll = await row(tester, reverse: reverse);
      final next = find.byIcon(reverse ? Symbols.chevron_left_rounded : Symbols.chevron_right_rounded);
      final prev = find.byIcon(reverse ? Symbols.chevron_right_rounded : Symbols.chevron_left_rounded);
      expect(prev, findsNothing);
      for (var i = 0; i < 3; i++) {
        await tester.tap(next);
        await tester.pumpAndSettle();
      }
      expect(scroll.offset, scroll.position.maxScrollExtent);
      expect(next, findsNothing);
      for (var i = 0; i < 3; i++) {
        await tester.tap(prev);
        await tester.pumpAndSettle();
      }
      expect(scroll.offset, 0);
      expect(prev, findsNothing);
    });
  }

  testWidgets('an ordinary wheel scrolls a standalone row in both directions', (tester) async {
    final scroll = await row(tester);
    for (final delta in [160.0, -160.0]) {
      await tester.sendEventToBinding(
        PointerScrollEvent(position: tester.getCenter(find.byType(ListView)), scrollDelta: Offset(0, delta)),
      );
      await tester.pumpAndSettle();
      expect(scroll.offset, delta > 0 ? 160 : 0);
    }
  });

  testWidgets('a tab can own its vertical scrollbar without losing horizontal controls or wheel scrolling', (
    tester,
  ) async {
    final vertical = ScrollController();
    addTearDown(vertical.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.linux),
        scrollBehavior: const MediaScrollBehavior(verticalScrollbars: false),
        home: Scaffold(
          body: SingleChildScrollView(
            controller: vertical,
            child: Column(
              children: [
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [for (var i = 0; i < 12; i++) SizedBox(width: 125, height: 80, child: Text('Tab $i'))],
                  ),
                ),
                const SizedBox(height: 900),
              ],
            ),
          ),
        ),
      ),
    );
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    const point = Offset(300, 30);
    await mouse.addPointer(location: point);
    await tester.pumpAndSettle();
    expect(find.byType(Scrollbar), findsNothing);
    await tester.tap(find.byIcon(Symbols.chevron_right_rounded));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('Tab 0')).dx, lessThan(0));
    await tester.sendEventToBinding(const PointerScrollEvent(position: point, scrollDelta: Offset(0, 50)));
    await tester.pumpAndSettle();
    expect(vertical.offset, 50);
  });

  testWidgets('no arrows when everything fits', (tester) async {
    await row(tester, count: 3);
    expect(find.byType(IconButton), findsNothing);
  });
}
