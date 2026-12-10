import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../media/media_hub.dart';
import '../../../media/media_item.dart';
import 'home_cache.dart';
import 'home_engine.dart';
import 'home_row.dart';

/// Where the Home feed reads the server shelves from. The app adapts `DiscoverProvider` to this, so the feed
/// is testable without the whole provider graph.
abstract interface class HomeShelfSource implements Listenable {
  List<MediaItem> get onDeck;
  List<MediaHub> get hubs;

  /// Whether the Continue Watching / Next Up fetch has not finished yet.
  bool get isOnDeckLoading;

  /// Whether the hub fetch has not finished yet.
  bool get areHubsLoading;

  Future<void> load();
}

/// Builds Home from a [HomeShelfSource] and keeps a per-profile snapshot so the next open paints at once.
///
/// Cache first: [start] shows the snapshot (if any) before the shelves arrive, and the shelves replace it
/// once both have loaded. A live build is saved back to the cache.
class HomeFeed extends ChangeNotifier {
  HomeFeed({
    required this.source,
    required this.cache,
    required this.profileKey,
    required this.titles,
    DateTime Function()? clock,
    this.sources = defaultHomeSources,
  }) : _clock = clock ?? DateTime.now;

  final HomeShelfSource source;
  final HomeCacheStore cache;
  final String profileKey;
  final HomeRowTitles titles;
  final List<HomeRowSource> sources;
  final DateTime Function() _clock;

  HomeModel _model = HomeModel.empty;
  bool _fromCache = false;
  bool _live = false;
  bool _started = false;
  bool _disposed = false;

  HomeModel get model => _model;

  /// Whether [model] is the cached snapshot, not yet replaced by live shelves.
  bool get isFromCache => _fromCache;

  /// Whether [model] came from loaded shelves.
  bool get isLive => _live;

  /// Whether nothing is shown yet and shelves are still loading.
  bool get isWaiting => _model.isEmpty && (source.isOnDeckLoading || source.areHubsLoading);

  Future<void> start() async {
    if (_started) return;
    _started = true;
    source.addListener(_onSourceChanged);
    final snapshot = HomeSnapshot.tryDecode(await cache.read(profileKey));
    if (_disposed) return;
    if (snapshot != null && !_live) {
      _model = HomeModel(spotlight: snapshot.spotlight, rows: snapshot.rows);
      _fromCache = true;
      notifyListeners();
    }
    _onSourceChanged();
  }

  void _onSourceChanged() {
    if (_disposed) return;
    final onDeck = source.onDeck;
    final hubs = source.hubs;
    final loading = source.isOnDeckLoading || source.areHubsLoading;
    // Never swap a cached page for a half-loaded one; wait for both shelves.
    if (loading && (_fromCache || (onDeck.isEmpty && hubs.isEmpty))) {
      notifyListeners();
      return;
    }
    final signature = (onDeck, hubs, _dayOf(_clock()));
    if (_live && _sameSignature(signature)) return;
    _lastSignature = signature;
    _model = buildHome(
      HomeInputs(onDeck: onDeck, hubs: hubs, titles: titles, day: _clock(), seed: profileKey),
      sources: sources,
    );
    _fromCache = false;
    _live = !loading;
    notifyListeners();
    if (_live) unawaited(_save());
  }

  (List<MediaItem>, List<MediaHub>, String)? _lastSignature;

  bool _sameSignature((List<MediaItem>, List<MediaHub>, String) next) {
    final last = _lastSignature;
    return last != null && identical(last.$1, next.$1) && identical(last.$2, next.$2) && last.$3 == next.$3;
  }

  static String _dayOf(DateTime time) => '${time.year}-${time.month}-${time.day}';

  Future<void> _save() async {
    final snapshot = HomeSnapshot(savedAt: _clock(), spotlight: _model.spotlight, rows: _model.rows);
    await cache.write(profileKey, snapshot.encode());
  }

  @override
  void dispose() {
    _disposed = true;
    source.removeListener(_onSourceChanged);
    super.dispose();
  }
}
