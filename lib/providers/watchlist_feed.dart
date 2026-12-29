import 'dart:async';

import 'package:flutter/foundation.dart';

import '../media/media_item.dart';
import '../services/catalog/catalog_source.dart';
import '../services/local_watchlist.dart';

/// A connected account owns its own paging and failure state. Switching an
/// Explore source never redirects an in-flight read or mutation to a new list.
class WatchlistFeed extends ChangeNotifier {
  WatchlistFeed(this.source) {
    source.watchlistChanges.addListener(_onChange);
  }

  final CatalogSource source;
  final _items = <String, MediaItem>{};
  Iterable<MediaItem> get items => _items.values;
  int _page = 0;
  int _revision = 0;
  bool loading = false;
  bool failed = false;
  bool _retryReplace = true;
  bool hasMore = false;
  bool _visible = true;
  bool _dirty = false;
  bool _allPages = false;
  bool _disposed = false;
  Timer? _timer;

  void _onChange() {
    _dirty = true;
    _timer?.cancel();
    // Providers signal optimistic changes and report their final result again.
    if (_visible) _timer = Timer(const Duration(milliseconds: 550), () => unawaited(refresh()));
  }

  void setVisible(bool visible) {
    _visible = visible;
    if (!visible) {
      _timer?.cancel();
    } else if (_dirty || (_page == 0 && !loading)) {
      unawaited(refresh());
    } else {
      _continuePaging();
    }
  }

  /// Search and sorting must include items past the currently displayed page.
  /// Publish one page at a time and stop when hidden, cleared, or disconnected.
  void setAllPages(bool enabled) {
    _allPages = enabled;
    _continuePaging();
  }

  void _continuePaging() {
    if (_allPages && _visible && !_dirty && !failed && hasMore && !loading) unawaited(loadMore());
  }

  Future<void> refresh() => _fetch(replace: true);
  Future<void> retry() => _fetch(replace: _retryReplace);
  Future<void> loadMore() => _fetch(replace: false);

  Future<void> _fetch({required bool replace}) async {
    if (_disposed || !_visible || (!replace && (loading || !hasMore))) return;
    if (replace) {
      _timer?.cancel();
      _dirty = false;
    }
    final revision = ++_revision;
    final through = replace ? (_page == 0 ? 1 : _page) : _page + 1;
    loading = true;
    failed = false;
    notifyListeners();
    try {
      // Re-read the entire visible range when membership changes. Publish it
      // atomically so a failure on page two keeps the previous results intact.
      final fresh = <String, MediaItem>{};
      var page = replace ? 0 : _page;
      var more = true;
      while (more && page < through) {
        final result = await source.fetchRow(CatalogRowId.watchlist, page: ++page, limit: 100);
        if (_disposed || revision != _revision) return;
        final before = fresh.length;
        for (final title in result.items) {
          final item = title.toMediaItem();
          final key = LocalWatchlist.keyOf(item);
          if (key != null && (replace || !_items.containsKey(key))) fresh[key] = item;
        }
        // Some providers ignore offsets and repeat the last page.
        more = result.hasMore && fresh.length > before;
      }
      if (replace) _items.clear();
      _items.addAll(fresh);
      _page = page;
      hasMore = more;
    } catch (_) {
      if (!_disposed && revision == _revision) {
        _retryReplace = replace;
        failed = true;
      }
    } finally {
      if (!_disposed && revision == _revision) {
        loading = false;
        notifyListeners();
        _continuePaging();
      }
    }
  }

  void remove(MediaItem item) {
    if (!_disposed && _items.remove(LocalWatchlist.keyOf(item)) != null) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    source.watchlistChanges.removeListener(_onChange);
    super.dispose();
  }
}
