import 'dart:async';

import 'package:flutter/material.dart';

import '../../../utils/app_logger.dart';

/// Build flag for the legacy detector: `--dart-define=NG_LEGACY_TAGS=true`. Off in every normal build; on, every
/// screen, dialog or sheet on TV that is not built from lib/ng gets a red corner tag with its name, and the name
/// is logged once as `NG legacy: <name>` so an emulator crawl can list what is left (`adb logcat | grep "NG legacy"`).
const bool ngLegacyTags = bool.fromEnvironment('NG_LEGACY_TAGS');

/// Marks content built from lib/ng. A route whose page holds one is not legacy.
class NgSurface extends StatelessWidget {
  const NgSurface({super.key, required this.name, required this.child});

  final String name;
  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

/// Marks upstream content hosted inside an NG surface (a tab of the shell, the classic library view). With the
/// flag on it carries the red tag itself; otherwise it is only its child.
class NgLegacy extends StatelessWidget {
  const NgLegacy({super.key, required this.name, required this.child});

  final String name;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!ngLegacyTags) return child;
    _NgLegacyLog.seen(name);
    return Stack(
      fit: StackFit.passthrough,
      children: [
        child,
        Positioned(
          top: 4,
          right: 4,
          child: IgnorePointer(child: NgLegacyTag(name: name)),
        ),
      ],
    );
  }
}

/// The red corner tag.
class NgLegacyTag extends StatelessWidget {
  const NgLegacyTag({super.key, required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(color: const Color(0xE6D32F2F), borderRadius: BorderRadius.circular(4)),
        child: Text(
          'LEGACY $name',
          style: const TextStyle(color: Color(0xFFFFFFFF), fontSize: 10, fontWeight: FontWeight.w700, height: 1.2),
        ),
      ),
    );
  }
}

abstract final class _NgLegacyLog {
  static final Set<String> _logged = {};

  static void seen(String name) {
    if (_logged.add(name)) appLogger.i('NG legacy: $name');
  }
}

/// Tracks the root navigator's routes for [NgLegacyRouteTags].
class NgLegacyObserver extends NavigatorObserver {
  final ValueNotifier<int> changes = ValueNotifier(0);
  final List<Route<dynamic>> _stack = [];

  List<Route<dynamic>> get routes => List.unmodifiable(_stack);

  void _changed() => changes.value++;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _stack.add(route);
    _changed();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _stack.remove(route);
    _changed();
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _stack.remove(route);
    _changed();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    final index = oldRoute == null ? -1 : _stack.indexOf(oldRoute);
    if (index >= 0 && newRoute != null) {
      _stack[index] = newRoute;
    } else if (newRoute != null) {
      _stack.add(newRoute);
    }
    _changed();
  }
}

/// The one observer the app installs when the flag is on.
final NgLegacyObserver ngLegacyObserver = NgLegacyObserver();

/// Draws a tag over the top-most route (and each dialog or sheet above the page) that has no [NgSurface] in
/// its content. Wrap the app's root with it; it checks once a second, and a name must hold for two checks, because
/// a route's content builds after it is pushed.
class NgLegacyRouteTags extends StatefulWidget {
  const NgLegacyRouteTags({super.key, required this.child, this._observer});

  final Widget child;
  final NgLegacyObserver? _observer;

  @override
  State<NgLegacyRouteTags> createState() => _NgLegacyRouteTagsState();
}

class _NgLegacyRouteTagsState extends State<NgLegacyRouteTags> {
  NgLegacyObserver get _observer => widget._observer ?? ngLegacyObserver;
  Timer? _timer;
  List<String> _names = const [];
  Set<String> _lastSeen = const {};

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _check());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _check() {
    if (!mounted) return;
    final names = <String>[];
    final routes = _observer.routes;
    // From the top: every popup above the page, then the page itself.
    for (final route in routes.reversed) {
      if (route is! ModalRoute || !route.isActive) continue;
      final name = legacyNameOf(route);
      if (name != null) names.add(name);
      if (route.opaque) break;
    }
    // A route's content builds a moment after it is pushed (the shell inside the profile session): only a name
    // seen on two checks in a row counts, so the log has no names of NG screens caught half-built.
    final steady = [
      for (final name in names)
        if (_lastSeen.contains(name)) name,
    ];
    _lastSeen = names.toSet();
    for (final name in steady) {
      _NgLegacyLog.seen(name);
    }
    if (!_sameList(steady, _names)) setState(() => _names = steady);
  }

  static bool _sameList(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      textDirection: TextDirection.ltr,
      children: [
        widget.child,
        if (_names.isNotEmpty)
          Positioned(
            top: 4,
            left: 4,
            child: IgnorePointer(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final name in _names)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: NgLegacyTag(name: name),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// The name to show for [route] when its content has no [NgSurface], or null when it is NG.
@visibleForTesting
String? legacyNameOf(ModalRoute<dynamic> route) {
  final context = route.subtreeContext;
  if (context == null) return null;
  var isNg = false;
  String? first;
  void visit(Element element) {
    if (isNg) return;
    final widget = element.widget;
    if (widget is NgSurface) {
      isNg = true;
      return;
    }
    first ??= _meaningfulName(widget);
    element.visitChildElements(visit);
  }

  (context as Element).visitChildElements(visit);
  if (isNg) return null;
  final kind = switch (route) {
    PopupRoute() => 'dialog',
    _ => 'route',
  };
  return '$kind ${route.settings.name ?? first ?? route.runtimeType}';
}

const _framework = {
  'Semantics',
  'Builder',
  'StatefulBuilder',
  'Material',
  'Focus',
  'FocusScope',
  'Actions',
  'Shortcuts',
  'PrimaryScrollController',
  'RepaintBoundary',
  'IgnorePointer',
  'AnimatedBuilder',
  'Listener',
  'Padding',
  'Align',
  'Center',
  'SizedBox',
  'ConstrainedBox',
  'DefaultTextStyle',
  'Theme',
  'MediaQuery',
  'SafeArea',
  'KeyedSubtree',
  'Offstage',
  'TickerMode',
  'Container',
  'DecoratedBox',
  'ClipRRect',
  'ClipRect',
  'FadeTransition',
  'SlideTransition',
  'ScaleTransition',
  'CustomSingleChildLayout',
  'Stack',
  'Positioned',
  'DisplayFeatureSubScreen',
  'TapRegionSurface',
  'Overlay',
  'Navigator',
  'HeroControllerScope',
  'Title',
  'CallbackShortcuts',
  'BlockSemantics',
  'ExcludeSemantics',
  'ModalBarrier',
  'AnimatedModalBarrier',
  'Dialog',
  'AlertDialog',
  'Scaffold',
};

/// Flutter's own private widgets that sit between a route and its content.
const _frameworkPrivate = {
  '_FocusInheritedScope',
  '_ActionsScope',
  '_ShortcutsScope',
  '_FocusTraversalGroupMarker',
  '_EffectiveTickerMode',
  '_InheritedTheme',
  '_MediaQueryFromView',
  '_ScaffoldScope',
  '_BodyBuilder',
  '_InkFeatures',
  '_MaterialInterior',
  '_ScrollableScope',
  '_DialogFullscreenControllerScope',
  '_ModalScopeStatus',
  '_ModalScope',
  '_InheritedProviderScope',
  '_LocalizationsScope',
  '_SemanticsScope',
  '_RawViewInternal',
  '_CaptureAll',
  '_InheritedCupertinoTheme',
  '_DialogScope',
  '_ModalBarrierGestureDetector',
  '_PopupMenuRouteLayout',
};

/// The source class to report: the first widget under the route that is not framework plumbing, private names
/// included (`_SortSheet` matches the inventory row better than `AlertDialog`).
String? _meaningfulName(Widget widget) {
  final name = widget.runtimeType.toString().replaceAll(RegExp(r'<.*>$'), '');
  if (_framework.contains(name) || _frameworkPrivate.contains(name)) return null;
  if (name.startsWith('_') && (name.endsWith('Scope') || name.endsWith('Marker') || name.contains('Inherited'))) {
    return null;
  }
  return name;
}
