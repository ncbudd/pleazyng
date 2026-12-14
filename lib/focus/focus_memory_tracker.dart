import 'dart:async';

import 'package:flutter/material.dart';

/// Reusable focus memory tracker for screens with multiple focusable items.
/// Tracks which item was last focused and provides focus restoration.
class FocusMemoryTracker {
  final Map<String, FocusNode> _nodes = {};
  final Set<String> _focused = {};
  final VoidCallback? _onFocusChanged;
  final String _debugLabelPrefix;
  String? _lastFocusedKey;
  String? _rememberedKey;

  /// Set while the focus pass that took focus from the remembered item, which
  /// could no longer take it, is being applied (until the next microtask).
  bool _rememberedLostFocusability = false;

  FocusMemoryTracker({this._onFocusChanged, this._debugLabelPrefix = 'focus'});

  FocusNode get(String key, {String? debugLabel}) {
    return _nodes.putIfAbsent(key, () {
      final node = FocusNode(debugLabel: debugLabel ?? '${_debugLabelPrefix}_$key');
      node.addListener(() {
        final wasFocused = _focused.contains(key);
        if (node.hasFocus && !wasFocused) {
          _focused.add(key);
          if (!_rememberedItemLostFocusability(key)) _rememberedKey = key;
          _lastFocusedKey = key;
          _onFocusChanged?.call();
        } else if (!node.hasFocus && wasFocused) {
          _focused.remove(key);
          if (key == _rememberedKey && _isMountedButUnfocusable(node)) {
            _rememberedLostFocusability = true;
            scheduleMicrotask(() => _rememberedLostFocusability = false);
          }
          _onFocusChanged?.call();
        }
      });
      return node;
    });
  }

  /// Get the last focused key (for focus restoration)
  String? get lastFocusedKey => _lastFocusedKey;

  /// The last item focused on purpose, for returning to it later.
  ///
  /// Unlike [lastFocusedKey], this skips the fallback focus that lands on a
  /// neighbour when the focused item stops taking focus while it stays
  /// mounted (an `ExcludeFocus` ancestor switching on, e.g. a side rail that
  /// closes and makes its library rows unfocusable). Restoring to this key
  /// returns to the item that was left once it can take focus again, instead
  /// of to whichever neighbour caught the fallback.
  String? get rememberedKey => _rememberedKey;

  /// Whether focus is arriving at [key] in the same focus pass that took it
  /// from the remembered item because that item, still mounted, can no longer
  /// take focus: the framework's fallback, not a move by the user. Any later
  /// move to another item does update the memory.
  bool _rememberedItemLostFocusability(String key) {
    final rememberedKey = _rememberedKey;
    if (rememberedKey == null || rememberedKey == key) return false;
    final remembered = _nodes[rememberedKey];
    if (remembered == null || !_isMountedButUnfocusable(remembered)) return false;
    // The pass notifies the losing and the gaining node in either order.
    return _rememberedLostFocusability || _focused.contains(rememberedKey);
  }

  static bool _isMountedButUnfocusable(FocusNode node) => (node.context?.mounted ?? false) && !node.canRequestFocus;

  /// Check if a key is currently focused
  bool isFocused(String key) => _focused.contains(key);

  /// Get a node without creating it (returns null if not found)
  FocusNode? nodeFor(String key) => _nodes[key];

  /// Restore focus to the last focused item, or fallback if provided
  /// Returns true if focus was successfully restored
  bool restoreFocus({String? fallbackKey}) {
    if (_lastFocusedKey != null) {
      final node = _nodes[_lastFocusedKey];
      if (node != null) {
        node.requestFocus();
        return true;
      }
    }
    if (fallbackKey != null) {
      final node = _nodes[fallbackKey];
      if (node != null) {
        node.requestFocus();
        return true;
      }
    }
    return false;
  }

  /// Remove nodes not in the given set of valid keys (prunes stale nodes)
  void pruneExcept(Set<String> validKeys) {
    final toRemove = _nodes.keys.where((k) => !validKeys.contains(k)).toList();
    for (final key in toRemove) {
      _nodes[key]?.dispose();
      _nodes.remove(key);
      _focused.remove(key);
    }
    if (_lastFocusedKey != null && !validKeys.contains(_lastFocusedKey)) {
      _lastFocusedKey = null;
    }
    if (_rememberedKey != null && !validKeys.contains(_rememberedKey)) {
      _rememberedKey = null;
    }
  }

  /// Dispose all nodes
  void dispose() {
    for (final node in _nodes.values) {
      node.dispose();
    }
    _nodes.clear();
    _focused.clear();
  }
}
