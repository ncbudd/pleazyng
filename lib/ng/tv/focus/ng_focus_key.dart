import 'package:flutter/foundation.dart';

/// A stable, slash-separated focus path such as `home/row:continue/item:plex:abc:123`.
@immutable
class NgFocusKey {
  /// Parses [path] by splitting on `/`.
  ///
  /// [path] must be non-empty and must not contain empty segments.
  NgFocusKey(this.path)
    : assert(path.isNotEmpty, 'NgFocusKey path must not be empty'),
      _segments = List<String>.unmodifiable(path.split('/')) {
    assert(_segments.every((segment) => segment.isNotEmpty), 'NgFocusKey path must not contain empty segments: $path');
  }

  /// Creates a focus key from a non-empty list of non-empty [segments].
  NgFocusKey.of(List<String> segments)
    : assert(segments.isNotEmpty, 'NgFocusKey segments must not be empty'),
      assert(
        segments.every((segment) => segment.isNotEmpty && !segment.contains('/')),
        'NgFocusKey segments must be non-empty and must not contain "/"',
      ),
      _segments = List<String>.unmodifiable(segments),
      path = segments.join('/');

  const NgFocusKey._(this.path, this._segments);

  /// The canonical slash-separated path string.
  final String path;
  final List<String> _segments;

  /// Unmodifiable list of path segments.
  List<String> get segments => _segments;

  /// Returns a child key by appending [segment] to this key.
  NgFocusKey child(String segment) {
    assert(
      segment.isNotEmpty && !segment.contains('/'),
      'NgFocusKey segment must be non-empty and must not contain "/": $segment',
    );
    return NgFocusKey._('$path/$segment', List<String>.unmodifiable([..._segments, segment]));
  }

  /// Returns the parent key, or `null` if this key has only one segment.
  NgFocusKey? get parent {
    if (_segments.length <= 1) return null;
    final parentSegments = List<String>.unmodifiable(_segments.sublist(0, _segments.length - 1));
    return NgFocusKey._(parentSegments.join('/'), parentSegments);
  }

  /// Returns whether this key is equal to [ancestor] or is a descendant of it by segments.
  bool isWithin(NgFocusKey ancestor) {
    final ancestorSegments = ancestor._segments;
    if (_segments.length < ancestorSegments.length) return false;
    for (var i = 0; i < ancestorSegments.length; i++) {
      if (_segments[i] != ancestorSegments[i]) return false;
    }
    return true;
  }

  @override
  bool operator ==(Object other) => identical(this, other) || (other is NgFocusKey && other.path == path);

  @override
  int get hashCode => path.hashCode;

  @override
  String toString() => path;
}
