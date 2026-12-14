import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/ng/tv/detail/ng_first_focus.dart';

/// A detail page must show its focus ring at once on every way in. Arriving from a card menu (or a pop), the
/// screen's own node can still hold focus, and a control's autofocus then never fires.
void main() {
  final screen = FocusNode(debugLabel: 'screen');
  final first = FocusNode(debugLabel: 'first');
  final wanted = FocusNode(debugLabel: 'wanted');
  final outside = FocusNode(debugLabel: 'outside');

  tearDownAll(() {
    for (final n in [screen, first, wanted, outside]) {
      n.dispose();
    }
  });

  Widget app({FocusNode? Function()? primary}) => MaterialApp(
    home: Scaffold(
      body: Column(
        children: [
          Focus(focusNode: outside, child: const SizedBox(width: 10, height: 10)),
          Focus(
            focusNode: screen,
            autofocus: true,
            child: NgFirstFocus(
              primary: primary,
              child: Column(
                children: [
                  Focus(focusNode: first, child: const SizedBox(width: 100, height: 20)),
                  Focus(focusNode: wanted, child: const SizedBox(width: 100, height: 20)),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );

  testWidgets('focus lands on the first control although the screen node holds it', (tester) async {
    await tester.pumpWidget(app());
    await tester.pump();
    await tester.pump();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'first');
  });

  testWidgets('the page\'s own primary control is the one that gets it', (tester) async {
    await tester.pumpWidget(app(primary: () => wanted));
    await tester.pump();
    await tester.pump();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'wanted');
  });

  testWidgets('focus resting on the page\'s own key-catching node (no ring) is not landed: a control takes it', (
    tester,
  ) async {
    final catcher = FocusNode(debugLabel: 'catcher', skipTraversal: true);
    addTearDown(catcher.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Focus(
          focusNode: screen,
          child: NgFirstFocus(
            child: Focus(
              focusNode: catcher,
              autofocus: true,
              skipTraversal: true,
              child: Column(
                children: [Focus(focusNode: first, child: const SizedBox(width: 100, height: 20))],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.pump();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'first');
  });

  testWidgets('it never takes focus back after it has landed', (tester) async {
    await tester.pumpWidget(app());
    await tester.pump();
    await tester.pump();
    outside.requestFocus();
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'outside');
  });

  testWidgets('a page with nothing focusable yet takes focus the frame its control appears', (tester) async {
    final show = ValueNotifier(false);
    addTearDown(show.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Focus(
          focusNode: screen,
          autofocus: true,
          child: NgFirstFocus(
            child: ValueListenableBuilder<bool>(
              valueListenable: show,
              builder: (context, on, _) => on
                  ? Focus(focusNode: first, child: const SizedBox(width: 100, height: 20))
                  : const SizedBox(width: 100, height: 20),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'screen');
    show.value = true;
    await tester.pump();
    await tester.pump();
    await tester.pump();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'first');
  });
}
