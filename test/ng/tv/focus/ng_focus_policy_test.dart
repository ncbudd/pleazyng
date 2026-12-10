import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/ng/tv/focus/ng_focus_policy.dart';

void main() {
  group('classifyFocusArrival', () {
    test('explicitRequest wins over forcedOut and userInput', () {
      expect(
        classifyFocusArrival(explicitRequest: true, previousForcedOut: true, userInputSinceLastArrival: true),
        NgFocusCause.explicit,
      );
      expect(
        classifyFocusArrival(explicitRequest: true, previousForcedOut: false, userInputSinceLastArrival: false),
        NgFocusCause.explicit,
      );
    });

    test('previousForcedOut classifies as framework even with user input', () {
      expect(
        classifyFocusArrival(explicitRequest: false, previousForcedOut: true, userInputSinceLastArrival: true),
        NgFocusCause.framework,
      );
      expect(
        classifyFocusArrival(explicitRequest: false, previousForcedOut: true, userInputSinceLastArrival: false),
        NgFocusCause.framework,
      );
    });

    test('userInputSinceLastArrival classifies as user when not forced out', () {
      expect(
        classifyFocusArrival(explicitRequest: false, previousForcedOut: false, userInputSinceLastArrival: true),
        NgFocusCause.user,
      );
    });

    test('defaults to framework when no signal is active', () {
      expect(
        classifyFocusArrival(explicitRequest: false, previousForcedOut: false, userInputSinceLastArrival: false),
        NgFocusCause.framework,
      );
    });

    test('shouldRemember ignores framework arrivals', () {
      expect(shouldRemember(NgFocusCause.explicit), isTrue);
      expect(shouldRemember(NgFocusCause.user), isTrue);
      expect(shouldRemember(NgFocusCause.framework), isFalse);
    });
  });

  group('isForcedOut', () {
    test('returns false for null and true for unmounted node', () {
      expect(isForcedOut(null), isFalse);

      final unmounted = FocusNode();
      addTearDown(unmounted.dispose);
      expect(isForcedOut(unmounted), isTrue);
    });

    testWidgets('reflects mounted, ExcludeFocus, and unmounted states', (tester) async {
      final node = FocusNode();
      addTearDown(node.dispose);
      final excluding = ValueNotifier<bool>(false);
      addTearDown(excluding.dispose);
      final mounted = ValueNotifier<bool>(true);
      addTearDown(mounted.dispose);

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: ValueListenableBuilder<bool>(
            valueListenable: mounted,
            builder: (context, isMounted, _) {
              if (!isMounted) return const SizedBox.shrink();
              return ValueListenableBuilder<bool>(
                valueListenable: excluding,
                builder: (context, isExcluding, _) => ExcludeFocus(
                  excluding: isExcluding,
                  child: Focus(focusNode: node, child: const SizedBox(width: 20, height: 20)),
                ),
              );
            },
          ),
        ),
      );

      expect(isForcedOut(node), isFalse);

      excluding.value = true;
      await tester.pump();
      expect(isForcedOut(node), isTrue);

      excluding.value = false;
      await tester.pump();
      expect(isForcedOut(node), isFalse);

      mounted.value = false;
      await tester.pump();
      expect(isForcedOut(node), isTrue);
    });
  });
}
