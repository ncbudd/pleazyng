import '../../tv/focus/ng_focus_key.dart';

// ignore: unused-code
/// Stores per-route focus, tab, and scroll memory keyed by route instance identity.
class NgMemoryStore {
  final Map<Object, NgRouteMemory> _routes = Map<Object, NgRouteMemory>.identity();

  /// Returns the [NgRouteMemory] associated with [routeInstance], creating one if needed.
  NgRouteMemory routeMemory(Object routeInstance) => _routes.putIfAbsent(routeInstance, NgRouteMemory.new);

  /// Drops all stored memory for [routeInstance].
  void forgetRoute(Object routeInstance) {
    _routes.remove(routeInstance);
  }

  /// Number of route instances currently tracked in this store.
  int get routeCount => _routes.length;
}

/// Focus, tab, and scroll positions remembered for a single route instance.
class NgRouteMemory {
  final Map<NgFocusKey, NgFocusKey> _focusByRegion = <NgFocusKey, NgFocusKey>{};
  final Map<NgFocusKey, String> _tabsByScreen = <NgFocusKey, String>{};
  final Map<NgFocusKey, double> _scrollByRegion = <NgFocusKey, double>{};

  /// Returns the remembered focus target inside [region], if any.
  NgFocusKey? focusIn(NgFocusKey region) => _focusByRegion[region];

  /// Remembers [item] as the last focused target within [region].
  void rememberFocus(NgFocusKey region, NgFocusKey item) {
    assert(item.isWithin(region), 'Focus item "$item" must be within region "$region"');
    _focusByRegion[region] = item;
  }

  /// Returns the remembered tab id for [screen], if any.
  String? tab(NgFocusKey screen) => _tabsByScreen[screen];

  /// Remembers [tab] for [screen].
  void rememberTab(NgFocusKey screen, String tab) {
    _tabsByScreen[screen] = tab;
  }

  /// Returns the remembered scroll offset for [region], if any.
  double? scrollOffset(NgFocusKey region) => _scrollByRegion[region];

  /// Remembers [offset] for [region].
  void rememberScroll(NgFocusKey region, double offset) {
    _scrollByRegion[region] = offset;
  }

  /// Drops every focus, tab, and scroll entry whose key is within [region].
  void forgetWithin(NgFocusKey region) {
    _focusByRegion.removeWhere((key, _) => key.isWithin(region));
    _tabsByScreen.removeWhere((key, _) => key.isWithin(region));
    _scrollByRegion.removeWhere((key, _) => key.isWithin(region));
  }

  /// Clears all remembered focus, tab, and scroll positions for this route.
  void clear() {
    _focusByRegion.clear();
    _tabsByScreen.clear();
    _scrollByRegion.clear();
  }
}
