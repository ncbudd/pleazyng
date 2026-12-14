import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/ng/core/memory/ng_memory_store.dart';
import 'package:plezy/ng/tv/focus/ng_focus_controller.dart';
import 'package:plezy/ng/tv/focus/ng_focus_key.dart';
import 'package:plezy/ng/tv/focus/ng_focus_scope.dart';
import 'package:plezy/utils/platform_detector.dart';

/// The TV UI's canvas in logical pixels (NgCanvas, 12-10): the Shield's 960x540 dp screen laid out 1.25 times as
/// large, so everything renders at 0.8 of the S2 size.
const ngTvLogicalSize = Size(1200, 675);

NgFocusController? _harnessController;

/// The focus controller of the last [pumpNgTv] call.
NgFocusController get ngTvController => _harnessController!;

/// Pumps [child] on the 1200x675 logical TV canvas with TV mode forced, inside an [NgFocusScope].
///
/// The scope uses [controller] when given; otherwise the harness creates one over [memory] (or a fresh
/// [NgRouteMemory]) and disposes it when the test ends. Either way [ngTvController] returns it.
Future<void> pumpNgTv(WidgetTester tester, Widget child, {NgRouteMemory? memory, NgFocusController? controller}) async {
  tester.view.physicalSize = const Size(2400, 1350);
  tester.view.devicePixelRatio = 2.0;
  addTearDown(tester.view.reset);

  // A TV device, not a desktop forced into TV mode: the test host is Linux, so the desktop check is overridden too.
  await TvDetectionService.getInstance();
  TvDetectionService.setForceTVSync(true);
  PlatformDetector.debugSetIsDesktopOSOverride(false);
  addTearDown(() {
    TvDetectionService.setForceTVSync(false);
    PlatformDetector.debugSetIsDesktopOSOverride(null);
  });

  final routeMemory = memory ?? controller?.memory ?? NgRouteMemory();
  final effectiveController = controller ?? NgFocusController(memory: routeMemory);
  if (controller == null) addTearDown(effectiveController.dispose);
  _harnessController = effectiveController;
  addTearDown(() => _harnessController = null);

  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        body: NgFocusScope(memory: routeMemory, controller: effectiveController, child: child),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// Sends a key down and up for [key], then settles.
Future<void> pressKey(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

/// The [NgFocusKey] that holds primary focus, if primary focus is on a registered target.
NgFocusKey? focusedNgKey(WidgetTester tester) => _harnessController?.focusedKey;
