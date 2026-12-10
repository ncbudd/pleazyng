import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../media/media_item.dart';
import '../../../media/media_kind.dart';
import '../../../utils/app_logger.dart';
import '../titles/title_group.dart';
import '../titles/title_grouper.dart';

/// Where the global search gets its titles (every server of the profile in the app; a fake in tests).
abstract interface class NgSearchSource {
  Future<List<MediaItem>> search(String query);
}

/// The kinds the global search shows (S2 search-global.png: Movies, TV shows, Collections, in this order).
/// Episodes and people are not shown yet.
enum NgSearchKind {
  movies(MediaKind.movie),
  shows(MediaKind.show),
  collections(MediaKind.collection);

  const NgSearchKind(this.mediaKind);

  final MediaKind mediaKind;
}

/// Search across every server (S2 search-global.png). Typing waits [debounce] before searching; queries under
/// [minChars] show nothing; a slower answer for an older query is dropped. Copies of one title on several servers
/// or libraries are joined into one result, and results are split by kind, each kind in the order the source
/// returned it.
class NgGlobalSearch extends ChangeNotifier {
  NgGlobalSearch({required this.source, this.debounce = const Duration(milliseconds: 500), this.minChars = 2});

  /// Replaceable, so the screen can hand over a source built from newer providers.
  NgSearchSource source;
  final Duration debounce;
  final int minChars;

  String _query = '';
  Map<NgSearchKind, List<TitleGroup>> _byKind = const {};
  bool _searching = false;
  bool _failed = false;
  Timer? _timer;
  int _epoch = 0;
  bool _disposed = false;

  String get query => _query;
  bool get isSearching => _searching;
  bool get failed => _failed;

  /// Whether the query is long enough to have been searched.
  bool get hasQuery => _query.trim().length >= minChars;

  /// The results of one kind.
  List<TitleGroup> of(NgSearchKind kind) => _byKind[kind] ?? const [];

  List<TitleGroup> get movies => of(NgSearchKind.movies);
  List<TitleGroup> get shows => of(NgSearchKind.shows);
  List<TitleGroup> get collections => of(NgSearchKind.collections);

  /// Every result: movies, then shows, then collections.
  List<TitleGroup> get all => [for (final kind in NgSearchKind.values) ...of(kind)];

  /// The count on the "All" tab.
  int get total {
    var count = 0;
    for (final kind in NgSearchKind.values) {
      count += of(kind).length;
    }
    return count;
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  /// Sets the typed text; searches after [debounce] (at once with [immediate]).
  void setQuery(String text, {bool immediate = false}) {
    _query = text;
    _timer?.cancel();
    final epoch = ++_epoch;
    if (!hasQuery) {
      _byKind = const {};
      _searching = false;
      _failed = false;
      _notify();
      return;
    }
    _searching = true;
    _failed = false;
    _notify();
    if (immediate) {
      unawaited(_run(epoch));
    } else {
      _timer = Timer(debounce, () => unawaited(_run(epoch)));
    }
  }

  Future<void> _run(int epoch) async {
    final term = _query.trim();
    try {
      final items = await source.search(term);
      if (epoch != _epoch || _disposed) return;
      // Split by kind first, then join copies, so a group never mixes kinds.
      _byKind = {
        for (final kind in NgSearchKind.values)
          kind: _group([
            for (final item in items)
              if (item.kind == kind.mediaKind) item,
          ]),
      };
      _failed = false;
    } catch (error) {
      if (epoch != _epoch || _disposed) return;
      appLogger.w('NG global search failed', error: error);
      _byKind = const {};
      _failed = true;
    }
    _searching = false;
    _notify();
  }

  static List<TitleGroup> _group(List<MediaItem> items) => items.isEmpty ? const [] : groupTitles(items);
}
