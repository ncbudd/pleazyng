import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/ng/tv/focus/ng_back_ladder.dart';

void main() {
  group('NgBackLadder', () {
    test('evaluates rungs in enum order and innermost active step wins', () {
      final log = <String>[];
      var overlayActive = true;
      var outerPopActive = true;
      var innerPopActive = true;
      var railActive = true;

      final ladder = NgBackLadder(onExit: () => log.add('exit'));

      ladder.add(NgBackStep(rung: NgBackRung.goHome, isActive: () => true, run: () => log.add('goHome')));
      ladder.add(NgBackStep(rung: NgBackRung.focusRail, isActive: () => railActive, run: () => log.add('focusRail')));
      ladder.add(NgBackStep(rung: NgBackRung.popRoute, isActive: () => outerPopActive, run: () => log.add('popOuter')));
      final removeInnerPop = ladder.add(
        NgBackStep(rung: NgBackRung.popRoute, isActive: () => innerPopActive, run: () => log.add('popInner')),
      );
      ladder.add(
        NgBackStep(rung: NgBackRung.closeOverlay, isActive: () => overlayActive, run: () => log.add('closeOverlay')),
      );

      expect(ladder.handleBack(), NgBackOutcome.handled);
      expect(ladder.lastRung, NgBackRung.closeOverlay);
      expect(log, ['closeOverlay']);

      overlayActive = false;
      expect(ladder.handleBack(), NgBackOutcome.handled);
      expect(ladder.lastRung, NgBackRung.popRoute);
      expect(log.last, 'popInner');

      // Inactive inner step falls back to outer active step on same rung.
      innerPopActive = false;
      expect(ladder.handleBack(), NgBackOutcome.handled);
      expect(ladder.lastRung, NgBackRung.popRoute);
      expect(log.last, 'popOuter');

      // Remover removes its step cleanly; re-enabling innerPopActive after removal stays removed.
      removeInnerPop();
      innerPopActive = true;
      expect(ladder.handleBack(), NgBackOutcome.handled);
      expect(log.last, 'popOuter');

      outerPopActive = false;
      expect(ladder.handleBack(), NgBackOutcome.handled);
      expect(ladder.lastRung, NgBackRung.focusRail);
      expect(log.last, 'focusRail');

      railActive = false;
      expect(ladder.handleBack(), NgBackOutcome.handled);
      expect(ladder.lastRung, NgBackRung.goHome);
      expect(log.last, 'goHome');
    });

    test('requires two presses within exitWindow, re-arms after expiry, and disarms on handled rung', () {
      var now = DateTime(2026, 1, 1, 12, 0, 0);
      var armedCount = 0;
      var exitCount = 0;
      var stepActive = false;

      final ladder = NgBackLadder(
        onExit: () => exitCount++,
        onExitArmed: () => armedCount++,
        clock: () => now,
        exitWindow: const Duration(seconds: 3),
      );

      ladder.add(NgBackStep(rung: NgBackRung.popRoute, isActive: () => stepActive, run: () {}));

      // First press arms exit.
      expect(ladder.handleBack(), NgBackOutcome.exitArmed);
      expect(ladder.exitArmed, isTrue);
      expect(ladder.lastRung, isNull);
      expect(armedCount, 1);
      expect(exitCount, 0);

      // Handling any rung disarms exit.
      stepActive = true;
      expect(ladder.handleBack(), NgBackOutcome.handled);
      expect(ladder.exitArmed, isFalse);
      expect(ladder.lastRung, NgBackRung.popRoute);

      // Re-arm when inactive again.
      stepActive = false;
      expect(ladder.handleBack(), NgBackOutcome.exitArmed);
      expect(ladder.exitArmed, isTrue);
      expect(armedCount, 2);

      // Press after window expires re-arms instead of exiting.
      now = now.add(const Duration(seconds: 3));
      expect(ladder.handleBack(), NgBackOutcome.exitArmed);
      expect(ladder.exitArmed, isTrue);
      expect(ladder.lastRung, isNull);
      expect(armedCount, 3);
      expect(exitCount, 0);

      // Second press within window confirms exit.
      now = now.add(const Duration(seconds: 2));
      expect(ladder.handleBack(), NgBackOutcome.exit);
      expect(ladder.exitArmed, isFalse);
      expect(ladder.lastRung, isNull);
      expect(exitCount, 1);
    });
  });

  group('NgBackLadderScope', () {
    testWidgets('runs ladder once per physical Back press and ignores non-Back keys', (tester) async {
      var handledCount = 0;
      final ladder = NgBackLadder(onExit: () {});
      ladder.add(NgBackStep(rung: NgBackRung.popRoute, isActive: () => true, run: () => handledCount++));

      NgBackLadder? observedOf;
      NgBackLadder? observedMaybeOf;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: NgBackLadderScope(
              ladder: ladder,
              child: Builder(
                builder: (context) {
                  observedOf = NgBackLadderScope.of(context);
                  observedMaybeOf = NgBackLadderScope.maybeOf(context);
                  return const Focus(autofocus: true, child: SizedBox(width: 20, height: 20));
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(identical(observedOf, ladder), isTrue);
      expect(identical(observedMaybeOf, ladder), isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(handledCount, 0);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(handledCount, 1);

      // The Android TV remote's Back: goBack has no physical key on the test host, so pair it as the engine does.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.goBack, physicalKey: PhysicalKeyboardKey.escape);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.goBack, physicalKey: PhysicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(handledCount, 2);
    });
  });
}
