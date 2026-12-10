import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/focus/focus_memory_tracker.dart';

void main() {
  testWidgets('tracks and restores focus without a rebuild callback', (tester) async {
    final tracker = FocusMemoryTracker(debugLabelPrefix: 'test');
    addTearDown(tracker.dispose);
    final first = tracker.get('first');
    final second = tracker.get('second');

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              Focus(focusNode: first, child: const SizedBox(width: 10, height: 10)),
              Focus(focusNode: second, child: const SizedBox(width: 10, height: 10)),
            ],
          ),
        ),
      ),
    );

    first.requestFocus();
    await tester.pump();
    expect(tracker.lastFocusedKey, 'first');
    expect(tracker.isFocused('first'), isTrue);

    second.requestFocus();
    await tester.pump();
    expect(tracker.lastFocusedKey, 'second');
    expect(tracker.isFocused('first'), isFalse);
    expect(tracker.isFocused('second'), isTrue);

    first.requestFocus();
    await tester.pump();
    second.unfocus();
    expect(tracker.restoreFocus(), isTrue);
    await tester.pump();
    expect(first.hasFocus, isTrue);
  });

  testWidgets('uses the fallback key before any item has been focused', (tester) async {
    final tracker = FocusMemoryTracker(debugLabelPrefix: 'test');
    addTearDown(tracker.dispose);
    final fallback = tracker.get('fallback');

    await tester.pumpWidget(
      MaterialApp(
        home: Focus(focusNode: fallback, child: const SizedBox(width: 10, height: 10)),
      ),
    );

    expect(tracker.restoreFocus(fallbackKey: 'fallback'), isTrue);
    await tester.pump();
    expect(fallback.hasFocus, isTrue);
    expect(tracker.lastFocusedKey, 'fallback');
  });

  group('rememberedKey', () {
    Future<ValueNotifier<bool>> pumpRows(WidgetTester tester, FocusMemoryTracker tracker) async {
      final excluded = ValueNotifier(false);
      addTearDown(excluded.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                Focus(focusNode: tracker.get('header'), child: const SizedBox(width: 10, height: 10)),
                ValueListenableBuilder<bool>(
                  valueListenable: excluded,
                  builder: (context, value, _) => ExcludeFocus(
                    excluding: value,
                    child: Focus(focusNode: tracker.get('row'), child: const SizedBox(width: 10, height: 10)),
                  ),
                ),
                Focus(focusNode: tracker.get('other'), child: const SizedBox(width: 10, height: 10)),
              ],
            ),
          ),
        ),
      );
      return excluded;
    }

    testWidgets('skips the fallback focus when the remembered item stops taking focus', (tester) async {
      final tracker = FocusMemoryTracker(debugLabelPrefix: 'test');
      addTearDown(tracker.dispose);
      final excluded = await pumpRows(tester, tracker);

      tracker.get('header').requestFocus();
      await tester.pump();
      tracker.get('row').requestFocus();
      await tester.pump();
      expect(tracker.rememberedKey, 'row');

      // The row is excluded while focused: focus falls back to the header.
      excluded.value = true;
      await tester.pump();
      await tester.pump();
      expect(tracker.lastFocusedKey, 'header');
      expect(tracker.rememberedKey, 'row');

      // Once the row takes focus again it is the one to restore.
      excluded.value = false;
      await tester.pump();
      tracker.nodeFor(tracker.rememberedKey!)!.requestFocus();
      await tester.pump();
      expect(tracker.get('row').hasFocus, isTrue);
    });

    testWidgets('follows a later move to another item', (tester) async {
      final tracker = FocusMemoryTracker(debugLabelPrefix: 'test');
      addTearDown(tracker.dispose);
      final excluded = await pumpRows(tester, tracker);

      tracker.get('header').requestFocus();
      await tester.pump();
      tracker.get('row').requestFocus();
      await tester.pump();
      excluded.value = true;
      await tester.pump();
      await tester.pump();
      expect(tracker.rememberedKey, 'row');

      tracker.get('other').requestFocus();
      await tester.pump();
      expect(tracker.lastFocusedKey, 'other');
      expect(tracker.rememberedKey, 'other');
    });

    testWidgets('a move made after the item left focus normally is remembered', (tester) async {
      final tracker = FocusMemoryTracker(debugLabelPrefix: 'test');
      addTearDown(tracker.dispose);
      final excluded = await pumpRows(tester, tracker);
      final outside = FocusNode(debugLabel: 'untracked');
      addTearDown(outside.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                Focus(focusNode: tracker.get('header'), child: const SizedBox(width: 10, height: 10)),
                ValueListenableBuilder<bool>(
                  valueListenable: excluded,
                  builder: (context, value, _) => ExcludeFocus(
                    excluding: value,
                    child: Focus(focusNode: tracker.get('row'), child: const SizedBox(width: 10, height: 10)),
                  ),
                ),
                Focus(focusNode: tracker.get('other'), child: const SizedBox(width: 10, height: 10)),
                Focus(focusNode: outside, child: const SizedBox(width: 10, height: 10)),
              ],
            ),
          ),
        ),
      );

      tracker.get('row').requestFocus();
      await tester.pump();
      // Focus leaves for an untracked area while the row can still take it,
      // and only then is the row excluded: no fallback happened.
      outside.requestFocus();
      await tester.pump();
      excluded.value = true;
      await tester.pump();
      expect(tracker.rememberedKey, 'row');

      tracker.get('other').requestFocus();
      await tester.pump();
      expect(tracker.rememberedKey, 'other');
    });

    testWidgets('matches lastFocusedKey for ordinary moves', (tester) async {
      final tracker = FocusMemoryTracker(debugLabelPrefix: 'test');
      addTearDown(tracker.dispose);
      await pumpRows(tester, tracker);

      for (final key in ['header', 'row', 'other', 'header']) {
        tracker.get(key).requestFocus();
        await tester.pump();
        expect(tracker.lastFocusedKey, key);
        expect(tracker.rememberedKey, key);
      }
    });
  });
}
