import 'dart:async';

import '../../../media/media_item.dart';
import '../../../utils/app_logger.dart';
import '../../../utils/watch_state_notifier.dart';
import '../titles/title_group.dart';

/// The films with more than one copy that a loaded merged library knows, by each copy's global key.
class NgCopyRegistry {
  NgCopyRegistry._();

  static final NgCopyRegistry instance = NgCopyRegistry._();

  final Map<String, TitleGroup> _byCopy = {};

  /// Records [titles] (only those with two or more copies matter).
  void addAll(Iterable<TitleGroup> titles) {
    for (final title in titles) {
      if (title.copies.length < 2) continue;
      for (final copy in title.copies) {
        _byCopy[copy.item.globalKey] = title;
      }
    }
  }

  /// The other copies of the film [globalKey] is a copy of (empty when unknown or single).
  List<MediaItem> siblingsOf(String globalKey) {
    final title = _byCopy[globalKey];
    if (title == null) return const [];
    return [
      for (final copy in title.copies)
        if (copy.item.globalKey != globalKey) copy.item,
    ];
  }

  void clear() => _byCopy.clear();
}

/// Shared watched state (ARCHITECTURE §3.4): when one copy of a film is marked or finishes watched (or is marked
/// unwatched), the other copies follow, so the server's On Deck never brings the 1080p copy back after the 4K
/// one was watched. Runs while [enabled] says so (the "Share watched state" choice).
class NgCopyWatchSync {
  NgCopyWatchSync({
    required this.enabled,
    required this.mark,
    NgCopyRegistry? registry,
    Stream<WatchStateEvent>? events,
  }) : _registry = registry ?? NgCopyRegistry.instance {
    _subscription = (events ?? WatchStateNotifier().stream).listen(_onEvent);
  }

  final bool Function() enabled;

  /// Marks one copy (the app's normal watch action, so offline queues and trackers behave as usual).
  final Future<void> Function(MediaItem item, bool watched) mark;
  final NgCopyRegistry _registry;
  late final StreamSubscription<WatchStateEvent> _subscription;

  /// The last watched state seen or set per copy. A copy already in the wanted state is left alone, so the
  /// copies' own events never bounce back and forth.
  final Map<String, bool> _known = {};

  void _onEvent(WatchStateEvent event) {
    final watched = switch (event.changeType) {
      WatchStateChangeType.watched => event.isNowWatched ?? true,
      WatchStateChangeType.unwatched => event.isNowWatched ?? false,
      _ => null,
    };
    if (watched == null) return;
    _known[event.globalKey] = watched;
    if (!enabled()) return;
    for (final copy in _registry.siblingsOf(event.globalKey)) {
      final current = _known[copy.globalKey] ?? copy.isWatched;
      if (current == watched) continue;
      _known[copy.globalKey] = watched;
      unawaited(
        mark(copy, watched).catchError((Object error) {
          _known.remove(copy.globalKey);
          appLogger.w('NG: could not mark the other copy ${copy.globalKey}', error: error);
        }),
      );
    }
  }

  /// Another profile: what the one before had watched, and the films it was shown, say nothing about this one.
  void reset() {
    _known.clear();
    _registry.clear();
  }

  void dispose() => unawaited(_subscription.cancel());
}
