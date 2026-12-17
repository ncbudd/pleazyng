import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../../services/settings_service.dart';

abstract final class NgCanvas {
  static const Size size = Size(1200, 675);
}

/// TV embedders report anything from 960 to 3840 logical pixels across.
/// Keep the same amount of content at every density. On non-16:9 surfaces
/// extend the longer axis so the whole display remains usable without cropping.
class NgCanvasScale extends StatelessWidget {
  const NgCanvasScale({super.key, required this.child, this.desktop = false});

  final bool desktop;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.instanceOrNull;
    if (settings == null) return _surface(SettingsService.ngDisplayScale.defaultValue, child);

    final pref = SettingsService.ngDisplayScale;
    return ValueListenableBuilder<int>(
      valueListenable: settings.listenable(pref),
      child: desktop
          ? CallbackShortcuts(
              bindings: {
                for (final meta in [false, true]) ...{
                  SingleActivator(LogicalKeyboardKey.equal, control: !meta, meta: meta): () => _step(settings, 1),
                  SingleActivator(LogicalKeyboardKey.equal, control: !meta, meta: meta, shift: true): () =>
                      _step(settings, 1),
                  SingleActivator(LogicalKeyboardKey.add, control: !meta, meta: meta): () => _step(settings, 1),
                  SingleActivator(LogicalKeyboardKey.add, control: !meta, meta: meta, shift: true): () =>
                      _step(settings, 1),
                  SingleActivator(LogicalKeyboardKey.numpadAdd, control: !meta, meta: meta): () => _step(settings, 1),
                  SingleActivator(LogicalKeyboardKey.minus, control: !meta, meta: meta): () => _step(settings, -1),
                  SingleActivator(LogicalKeyboardKey.numpadSubtract, control: !meta, meta: meta): () =>
                      _step(settings, -1),
                  SingleActivator(LogicalKeyboardKey.digit0, control: !meta, meta: meta): () =>
                      unawaited(settings.reset(pref)),
                },
              },
              child: child,
            )
          : child,
      builder: (_, percent, child) => _surface(percent, child!),
    );
  }

  static void _step(SettingsService settings, int delta) {
    const pref = SettingsService.ngDisplayScale;
    const options = SettingsService.ngDisplayScaleOptions;
    final index = options.indexOf(settings.read(pref));
    final next = (index + delta).clamp(0, options.length - 1);
    if (next != index) unawaited(settings.write(pref, options[next]));
  }

  Widget _surface(int percent, Widget child) => LayoutBuilder(
    builder: (context, constraints) {
      final viewport = constraints.biggest;
      if (viewport.isEmpty || !viewport.isFinite) return const SizedBox.shrink();
      final fit = math.min(viewport.width / NgCanvas.size.width, viewport.height / NgCanvas.size.height);
      final scale = fit * percent / 100;
      final logical = viewport / scale;
      final outer = MediaQuery.of(context);
      final scrolling = ScrollConfiguration.of(context);
      // FittedBox transforms painting, semantics and hit tests together, including
      // the far edge when the logical canvas is larger than the display.
      return SizedBox.fromSize(
        size: viewport,
        child: FittedBox(
          child: SizedBox.fromSize(
            size: logical,
            child: MediaQuery(
              data: outer.copyWith(
                size: logical,
                devicePixelRatio: outer.devicePixelRatio * scale,
                padding: outer.padding / scale,
                viewPadding: outer.viewPadding / scale,
                viewInsets: outer.viewInsets / scale,
                systemGestureInsets: outer.systemGestureInsets / scale,
              ),
              child: desktop
                  ? ScrollConfiguration(
                      behavior: scrolling.copyWith(dragDevices: {...scrolling.dragDevices, PointerDeviceKind.mouse}),
                      child: child,
                    )
                  : child,
            ),
          ),
        ),
      );
    },
  );
}
