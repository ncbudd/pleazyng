import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/ng/core/memory/ng_memory_store.dart';
import 'package:plezy/ng/tv/focus/ng_focus_controller.dart';
import 'package:plezy/ng/tv/focus/ng_focus_key.dart';
import 'package:plezy/ng/tv/focus/ng_focus_policy.dart';
import 'package:plezy/ng/tv/focus/ng_focus_region.dart';
import 'package:plezy/ng/tv/focus/ng_focus_scope.dart';
import 'package:plezy/ng/tv/focus/ng_focus_target.dart';

import '../../harness/ng_tv_harness.dart';

final _shelfKey = NgFocusKey('shelf');
final _railKey = NgFocusKey('rail');
final _lateKey = NgFocusKey('late');

NgFocusKey _shelfItem(int index) => _shelfKey.child('item:$index');
NgFocusKey _railItem(int index) => _railKey.child('item:$index');
NgFocusKey _lateItem(int index) => _lateKey.child('item:$index');

class _ControllerHarnessScreen extends StatelessWidget {
  const _ControllerHarnessScreen({
    required this.onControllerReady,
    this.excludeShelf = false,
    this.excludeIndex,
    this.includeItem3 = true,
    this.shelfInitial,
    this.shelfRemembered = true,
    this.includeLateRegion = false,
    this.showLateTargets = false,
    this.lateInitial,
  });

  final ValueChanged<NgFocusController> onControllerReady;
  final bool excludeShelf;
  final int? excludeIndex;
  final bool includeItem3;
  final NgFocusKey? shelfInitial;
  final bool shelfRemembered;
  final bool includeLateRegion;
  final bool showLateTargets;
  final NgFocusKey? lateInitial;

  @override
  Widget build(BuildContext context) {
    onControllerReady(NgFocusScope.maybeOf(context)!);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ExcludeFocus(
          excluding: excludeShelf,
          child: NgFocusRegion(
            regionKey: _shelfKey,
            initial: shelfInitial,
            remembered: shelfRemembered,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < 4; i++)
                  if (i != 3 || includeItem3)
                    ExcludeFocus(
                      excluding: excludeIndex == i,
                      child: NgFocusTarget(focusKey: _shelfItem(i), child: const SizedBox(width: 40, height: 40)),
                    ),
              ],
            ),
          ),
        ),
        NgFocusRegion(
          regionKey: _railKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < 3; i++)
                NgFocusTarget(focusKey: _railItem(i), child: const SizedBox(width: 40, height: 40)),
            ],
          ),
        ),
        if (includeLateRegion)
          NgFocusRegion(
            regionKey: _lateKey,
            initial: lateInitial,
            child: showLateTargets
                ? Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      NgFocusTarget(focusKey: _lateItem(0), child: const SizedBox(width: 40, height: 40)),
                      NgFocusTarget(focusKey: _lateItem(1), child: const SizedBox(width: 40, height: 40)),
                    ],
                  )
                : const SizedBox.shrink(),
          ),
      ],
    );
  }
}

void main() {
  testWidgets('D-pad Right moves focus and records user cause in memory', (tester) async {
    final memory = NgRouteMemory();
    late NgFocusController controller;

    await pumpNgTv(tester, _ControllerHarnessScreen(onControllerReady: (c) => controller = c), memory: memory);

    expect(controller.focus(_shelfItem(0)), isTrue);
    await tester.pumpAndSettle();

    await pressKey(tester, LogicalKeyboardKey.arrowRight);

    expect(focusedNgKey(tester), _shelfItem(1));
    expect(memory.focusIn(_shelfKey), _shelfItem(1));
    expect(controller.lastArrivalCause, NgFocusCause.user);
    expect(controller.lastArrivalKey, _shelfItem(1));
  });

  testWidgets('framework-moved focus under ExcludeFocus does not overwrite memory', (tester) async {
    final memory = NgRouteMemory();
    late NgFocusController controller;
    var excludeShelf = false;
    late StateSetter setScreenState;

    await pumpNgTv(
      tester,
      StatefulBuilder(
        builder: (context, setState) {
          setScreenState = setState;
          return _ControllerHarnessScreen(excludeShelf: excludeShelf, onControllerReady: (c) => controller = c);
        },
      ),
      memory: memory,
    );

    controller.focus(_shelfItem(0));
    await tester.pumpAndSettle();
    await pressKey(tester, LogicalKeyboardKey.arrowRight);
    await pressKey(tester, LogicalKeyboardKey.arrowRight);

    expect(focusedNgKey(tester), _shelfItem(2));
    expect(memory.focusIn(_shelfKey), _shelfItem(2));

    setScreenState(() => excludeShelf = true);
    await tester.pumpAndSettle();

    expect(focusedNgKey(tester), isNot(_shelfItem(2)));
    expect(memory.focusIn(_shelfKey), _shelfItem(2));
    if (focusedNgKey(tester) != null) {
      expect(controller.lastArrivalCause, NgFocusCause.framework);
    }
  });

  testWidgets(
    'the rail trap: when the focused item stops taking focus, the fallback to a neighbour is not remembered',
    (tester) async {
      // The bug fixed in the old rail: closing it made the picked row unfocusable while it held focus; Flutter
      // handed focus to an earlier row in the same pass, and that row was remembered as the user's.
      final memory = NgRouteMemory();
      late NgFocusController controller;
      int? excludeIndex;
      late StateSetter setScreenState;

      await pumpNgTv(
        tester,
        StatefulBuilder(
          builder: (context, setState) {
            setScreenState = setState;
            return _ControllerHarnessScreen(excludeIndex: excludeIndex, onControllerReady: (c) => controller = c);
          },
        ),
        memory: memory,
      );

      controller.focus(_shelfItem(0));
      await tester.pumpAndSettle();
      await pressKey(tester, LogicalKeyboardKey.arrowRight);
      await pressKey(tester, LogicalKeyboardKey.arrowRight);
      expect(focusedNgKey(tester), _shelfItem(2));
      expect(memory.focusIn(_shelfKey), _shelfItem(2));

      setScreenState(() => excludeIndex = 2);
      await tester.pumpAndSettle();

      // Flutter moved focus to a neighbour target on its own.
      final fallback = focusedNgKey(tester);
      expect(fallback, isNotNull);
      expect(fallback, isNot(_shelfItem(2)));
      expect(controller.lastArrivalKey, fallback);
      expect(controller.lastArrivalCause, NgFocusCause.framework);
      expect(memory.focusIn(_shelfKey), _shelfItem(2));

      // Once the item can take focus again, the region returns to it.
      setScreenState(() => excludeIndex = null);
      await tester.pumpAndSettle();
      controller.focus(_railItem(0));
      await tester.pumpAndSettle();
      expect(controller.focusRegion(_shelfKey), isTrue);
      await tester.pumpAndSettle();
      expect(focusedNgKey(tester), _shelfItem(2));

      // A real move by the user is remembered as before.
      await pressKey(tester, LogicalKeyboardKey.arrowLeft);
      expect(focusedNgKey(tester), _shelfItem(1));
      expect(controller.lastArrivalCause, NgFocusCause.user);
      expect(memory.focusIn(_shelfKey), _shelfItem(1));
    },
  );

  testWidgets('framework-moved focus after target removal and direct requestFocus does not overwrite memory', (
    tester,
  ) async {
    final memory = NgRouteMemory();
    late NgFocusController controller;
    var includeItem3 = true;
    late StateSetter setScreenState;

    await pumpNgTv(
      tester,
      StatefulBuilder(
        builder: (context, setState) {
          setScreenState = setState;
          return _ControllerHarnessScreen(includeItem3: includeItem3, onControllerReady: (c) => controller = c);
        },
      ),
      memory: memory,
    );

    controller.focus(_shelfItem(0));
    await tester.pumpAndSettle();
    await pressKey(tester, LogicalKeyboardKey.arrowRight);
    await pressKey(tester, LogicalKeyboardKey.arrowRight);
    await pressKey(tester, LogicalKeyboardKey.arrowRight);

    expect(focusedNgKey(tester), _shelfItem(3));
    expect(memory.focusIn(_shelfKey), _shelfItem(3));

    setScreenState(() => includeItem3 = false);
    await tester.pumpAndSettle();

    expect(focusedNgKey(tester), isNot(_shelfItem(3)));
    expect(memory.focusIn(_shelfKey), _shelfItem(3));

    controller.nodeFor(_shelfItem(0))!.requestFocus();
    await tester.pumpAndSettle();

    expect(focusedNgKey(tester), _shelfItem(0));
    expect(controller.lastArrivalCause, NgFocusCause.framework);
    expect(memory.focusIn(_shelfKey), _shelfItem(3));
  });

  testWidgets('explicit controller.focus is recorded with explicit cause', (tester) async {
    final memory = NgRouteMemory();
    late NgFocusController controller;

    await pumpNgTv(tester, _ControllerHarnessScreen(onControllerReady: (c) => controller = c), memory: memory);

    expect(controller.focus(_shelfItem(2)), isTrue);
    await tester.pumpAndSettle();

    expect(focusedNgKey(tester), _shelfItem(2));
    expect(controller.lastArrivalCause, NgFocusCause.explicit);
    expect(controller.lastArrivalKey, _shelfItem(2));
    expect(memory.focusIn(_shelfKey), _shelfItem(2));
  });

  testWidgets('focusRegion resolves remembered, then initial, then first target, and respects remembered=false', (
    tester,
  ) async {
    final memory = NgRouteMemory();
    late NgFocusController controller;
    NgFocusKey? shelfInitial = _shelfItem(1);
    var shelfRemembered = true;
    late StateSetter setScreenState;

    await pumpNgTv(
      tester,
      StatefulBuilder(
        builder: (context, setState) {
          setScreenState = setState;
          return _ControllerHarnessScreen(
            shelfInitial: shelfInitial,
            shelfRemembered: shelfRemembered,
            onControllerReady: (c) => controller = c,
          );
        },
      ),
      memory: memory,
    );

    // No memory yet -> uses initial (item:1).
    expect(controller.focusRegion(_shelfKey), isTrue);
    await tester.pumpAndSettle();
    expect(focusedNgKey(tester), _shelfItem(1));

    // Remember item:2, move focus to rail, then restore shelf -> item:2.
    controller.focus(_shelfItem(2));
    await tester.pumpAndSettle();
    controller.focus(_railItem(0));
    await tester.pumpAndSettle();
    expect(focusedNgKey(tester), _railItem(0));

    expect(controller.focusRegion(_shelfKey), isTrue);
    await tester.pumpAndSettle();
    expect(focusedNgKey(tester), _shelfItem(2));

    // remembered: false ignores memory and falls back to initial (item:1).
    setScreenState(() => shelfRemembered = false);
    await tester.pumpAndSettle();
    controller.focus(_railItem(0));
    await tester.pumpAndSettle();

    expect(controller.focusRegion(_shelfKey), isTrue);
    await tester.pumpAndSettle();
    expect(focusedNgKey(tester), _shelfItem(1));

    // With no memory and no initial -> uses first registered target (item:0).
    memory.clear();
    setScreenState(() {
      shelfRemembered = true;
      shelfInitial = null;
    });
    await tester.pumpAndSettle();
    controller.focus(_railItem(0));
    await tester.pumpAndSettle();

    expect(controller.focusRegion(_shelfKey), isTrue);
    await tester.pumpAndSettle();
    expect(focusedNgKey(tester), _shelfItem(0));
  });

  testWidgets('pending region focuses initial target post-frame once targets arrive', (tester) async {
    final memory = NgRouteMemory();
    late NgFocusController controller;
    var showLateTargets = false;
    late StateSetter setScreenState;

    await pumpNgTv(
      tester,
      StatefulBuilder(
        builder: (context, setState) {
          setScreenState = setState;
          return _ControllerHarnessScreen(
            includeLateRegion: true,
            showLateTargets: showLateTargets,
            lateInitial: _lateItem(1),
            onControllerReady: (c) => controller = c,
          );
        },
      ),
      memory: memory,
    );

    expect(controller.focusRegion(_lateKey), isFalse);
    expect(controller.isPending(_lateKey), isTrue);

    setScreenState(() => showLateTargets = true);
    await tester.pumpAndSettle();

    expect(controller.isPending(_lateKey), isFalse);
    expect(focusedNgKey(tester), _lateItem(1));
    expect(controller.lastArrivalCause, NgFocusCause.explicit);
  });

  testWidgets('a later explicit focus drops an older pending region, so late targets cannot steal focus', (
    tester,
  ) async {
    final memory = NgRouteMemory();
    late NgFocusController controller;
    var showLateTargets = false;
    late StateSetter setScreenState;

    await pumpNgTv(
      tester,
      StatefulBuilder(
        builder: (context, setState) {
          setScreenState = setState;
          return _ControllerHarnessScreen(
            includeLateRegion: true,
            showLateTargets: showLateTargets,
            lateInitial: _lateItem(1),
            onControllerReady: (c) => controller = c,
          );
        },
      ),
      memory: memory,
    );

    expect(controller.focusRegion(_lateKey), isFalse);
    expect(controller.isPending(_lateKey), isTrue);
    expect(controller.focus(_railItem(0)), isTrue);
    await tester.pumpAndSettle();
    expect(controller.isPending(_lateKey), isFalse);

    setScreenState(() => showLateTargets = true);
    await tester.pumpAndSettle();
    expect(focusedNgKey(tester), _railItem(0));
  });

  test('memory is isolated per route instance in NgMemoryStore', () {
    final store = NgMemoryStore();
    final routeA = Object();
    final routeB = Object();

    final memA = store.routeMemory(routeA);
    final memB = store.routeMemory(routeB);

    memA.rememberFocus(_shelfKey, _shelfItem(2));

    expect(memA.focusIn(_shelfKey), _shelfItem(2));
    expect(memB.focusIn(_shelfKey), isNull);
  });
}
