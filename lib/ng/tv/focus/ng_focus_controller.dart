import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../core/memory/ng_memory_store.dart';
import 'ng_focus_key.dart';
import 'ng_focus_policy.dart';

/// Registration contract for a focusable region managed by [NgFocusController].
abstract interface class NgFocusRegionHandle {
  /// Key identifying this region.
  NgFocusKey get regionKey;

  /// Optional preferred initial target when no remembered focus applies.
  NgFocusKey? get initial;

  /// Whether [NgFocusController.focusRegion] should consult remembered focus for this region.
  bool get remembered;
}

/// Per-route focus registry, explicit focus coordinator, and focus-memory recorder.
class NgFocusController extends ChangeNotifier {
  /// Creates a controller backed by [memory], observing [focusManager] and [keyboard].
  NgFocusController({required this.memory, FocusManager? focusManager, HardwareKeyboard? keyboard})
    : _focusManager = focusManager ?? FocusManager.instance,
      _keyboard = keyboard ?? HardwareKeyboard.instance {
    _previousFocus = _focusManager.primaryFocus;
    _focusManager.addListener(_handleFocusChange);
    _keyboard.addHandler(_handleKeyEvent);
  }

  /// Route-scoped memory store used to persist focus per region.
  final NgRouteMemory memory;

  final FocusManager _focusManager;
  final HardwareKeyboard _keyboard;

  final Map<NgFocusKey, FocusNode> _targets = <NgFocusKey, FocusNode>{};
  final Map<FocusNode, NgFocusKey> _nodeToKey = <FocusNode, NgFocusKey>{};
  final Map<NgFocusKey, NgFocusRegionHandle> _regions = <NgFocusKey, NgFocusRegionHandle>{};
  final Set<NgFocusKey> _pendingRegions = <NgFocusKey>{};
  final Set<NgFocusKey> _scheduledPendingRegions = <NgFocusKey>{};

  FocusNode? _previousFocus;
  FocusNode? _pendingExplicitNode;
  bool _userInputSinceLastArrival = false;
  bool _disposed = false;

  NgFocusCause? _lastArrivalCause;
  NgFocusKey? _lastArrivalKey;

  /// Cause classified for the most recent registered target arrival, exposed for diagnostics and tests.
  NgFocusCause? get lastArrivalCause => _lastArrivalCause;

  /// Key of the target for the most recent registered target arrival, exposed for diagnostics and tests.
  NgFocusKey? get lastArrivalKey => _lastArrivalKey;

  /// Key of the current primary focus if it is a registered target.
  NgFocusKey? get focusedKey {
    final primary = _focusManager.primaryFocus;
    if (primary == null) return null;
    return _nodeToKey[primary];
  }

  /// Registers [node] for [key], scheduling resolution if any pending region contains [key].
  void register(NgFocusKey key, FocusNode node) {
    if (_disposed) return;

    final existingNode = _targets[key];
    if (existingNode != null && !identical(existingNode, node) && _nodeToKey[existingNode] == key) {
      _nodeToKey.remove(existingNode);
    }

    final existingKey = _nodeToKey[node];
    if (existingKey != null && existingKey != key && identical(_targets[existingKey], node)) {
      _targets.remove(existingKey);
    }

    _targets[key] = node;
    _nodeToKey[node] = key;

    for (final pending in _pendingRegions) {
      if (key.isWithin(pending)) {
        _schedulePendingResolution(pending);
      }
    }
  }

  /// Unregisters [key] if it is still mapped to [node].
  void unregister(NgFocusKey key, FocusNode node) {
    if (_disposed) return;
    if (!identical(_targets[key], node)) return;
    _targets.remove(key);
    if (_nodeToKey[node] == key) {
      _nodeToKey.remove(node);
    }
    if (identical(_pendingExplicitNode, node)) {
      _pendingExplicitNode = null;
    }
  }

  /// Returns the registered [FocusNode] for [key], if any.
  FocusNode? nodeFor(NgFocusKey key) => _targets[key];

  /// Returns the registered [NgFocusKey] for [node], if any.
  NgFocusKey? keyFor(FocusNode node) => _nodeToKey[node];

  /// Marks that pointer input occurred before the next focus arrival.
  void notePointerInput() {
    _userInputSinceLastArrival = true;
  }

  /// Explicitly requests focus for [key] if registered and focusable.
  ///
  /// The latest request wins: a region still pending from an earlier [focusRegion] is dropped (unless [key] is
  /// inside it), so a target that registers later cannot pull focus away from this one.
  ///
  /// Returns whether a focus request was issued.
  bool focus(NgFocusKey key) {
    if (_disposed) return false;
    final node = _targets[key];
    if (node == null || !node.canRequestFocus) {
      return false;
    }
    _pendingRegions.removeWhere((region) => !key.isWithin(region));
    if (node.hasPrimaryFocus) {
      // No focus change will be reported; record the explicit choice now.
      _pendingExplicitNode = null;
      _userInputSinceLastArrival = false;
      _lastArrivalCause = NgFocusCause.explicit;
      _lastArrivalKey = key;
      _rememberInRegions(key);
      return true;
    }
    _pendingExplicitNode = node;
    node.requestFocus();
    return true;
  }

  void _rememberInRegions(NgFocusKey key) {
    for (final regionKey in _regions.keys) {
      if (key.isWithin(regionKey)) {
        memory.rememberFocus(regionKey, key);
      }
    }
  }

  /// Registers a focus [region] handle with this controller.
  void registerRegion(NgFocusRegionHandle region) {
    if (_disposed) return;
    _regions[region.regionKey] = region;
    if (_pendingRegions.contains(region.regionKey) && _hasRegisteredTargetWithin(region.regionKey)) {
      _schedulePendingResolution(region.regionKey);
    }
  }

  /// Unregisters [region] if it is still the active handle for its key.
  void unregisterRegion(NgFocusRegionHandle region) {
    if (_disposed) return;
    if (identical(_regions[region.regionKey], region)) {
      _regions.remove(region.regionKey);
    }
  }

  /// Focuses [regionKey] via remembered item, `initial`, or first focusable target in registration order.
  ///
  /// If no focusable target is currently available, marks [regionKey] as pending and returns `false`.
  bool focusRegion(NgFocusKey regionKey) {
    if (_disposed) return false;
    final target = _findRegionTarget(regionKey);
    if (target != null) {
      _pendingRegions.remove(regionKey);
      return focus(target);
    }
    _pendingRegions.add(regionKey);
    return false;
  }

  /// Returns whether [regionKey] is waiting for a target to register.
  bool isPending(NgFocusKey regionKey) => _pendingRegions.contains(regionKey);

  bool _hasRegisteredTargetWithin(NgFocusKey regionKey) {
    for (final key in _targets.keys) {
      if (key.isWithin(regionKey)) return true;
    }
    return false;
  }

  void _schedulePendingResolution(NgFocusKey regionKey) {
    if (!_scheduledPendingRegions.add(regionKey)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduledPendingRegions.remove(regionKey);
      if (_disposed || !_pendingRegions.remove(regionKey)) return;
      final target = _findRegionTarget(regionKey);
      if (target != null) {
        focus(target);
      }
    });
  }

  NgFocusKey? _findRegionTarget(NgFocusKey regionKey) {
    final region = _regions[regionKey];
    if (region == null || region.remembered) {
      final remembered = memory.focusIn(regionKey);
      if (remembered != null && _isFocusable(remembered)) {
        return remembered;
      }
    }

    final initial = region?.initial;
    if (initial != null && _isFocusable(initial)) {
      return initial;
    }

    for (final entry in _targets.entries) {
      if (entry.key.isWithin(regionKey) && entry.value.canRequestFocus) {
        return entry.key;
      }
    }
    return null;
  }

  bool _isFocusable(NgFocusKey key) {
    final node = _targets[key];
    return node != null && node.canRequestFocus;
  }

  bool _handleKeyEvent(KeyEvent event) {
    if (event is KeyDownEvent || event is KeyRepeatEvent) {
      _userInputSinceLastArrival = true;
    }
    return false;
  }

  void _handleFocusChange() {
    if (_disposed) return;
    final next = _focusManager.primaryFocus;
    final previous = _previousFocus;
    if (identical(next, previous)) return;

    final nextKey = next != null ? _nodeToKey[next] : null;
    if (nextKey != null) {
      final cause = classifyFocusArrival(
        explicitRequest: identical(next, _pendingExplicitNode),
        previousForcedOut: isForcedOut(previous),
        userInputSinceLastArrival: _userInputSinceLastArrival,
      );
      _lastArrivalCause = cause;
      _lastArrivalKey = nextKey;

      if (shouldRemember(cause)) _rememberInRegions(nextKey);

      _pendingExplicitNode = null;
      _userInputSinceLastArrival = false;
      _previousFocus = next;
      notifyListeners();
      return;
    }

    // Input is consumed by the first focus change after it, wherever focus
    // went, so a later framework move into a target is not taken for the user's.
    _userInputSinceLastArrival = false;
    _previousFocus = next;
  }

  @override
  void dispose() {
    _disposed = true;
    _focusManager.removeListener(_handleFocusChange);
    _keyboard.removeHandler(_handleKeyEvent);
    _targets.clear();
    _nodeToKey.clear();
    _regions.clear();
    _pendingRegions.clear();
    _scheduledPendingRegions.clear();
    _pendingExplicitNode = null;
    _previousFocus = null;
    super.dispose();
  }
}
