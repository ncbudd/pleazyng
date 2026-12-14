import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../media/media_item.dart';
import '../../../media/media_kind.dart';
import '../../../media/media_person.dart';
import '../../../utils/app_logger.dart';
import '../titles/title_group.dart';
import '../titles/title_grouper.dart';

/// Where the global search gets its titles (every server of the profile in the app; a fake in tests).
abstract interface class NgSearchSource {
  Future<List<MediaItem>> search(String query);
}

/// What a source can add to the titles of its servers: the people of the servers (Keith's people search) and the
/// titles a connected Seerr knows that no server holds. Both are best effort: a failure is "none", never an error.
abstract interface class NgSearchExtras {
  Future<List<MediaPerson>> people(String query);

  /// Titles that can be requested; null when no request service is connected.
  Future<List<MediaItem>?> requestable(String query);
}

/// The kinds the global search shows (S2 search-global.png: Movies, TV shows, Collections, in this order), then
/// People and the titles that are not in the library yet (Seerr) when the source has them.
enum NgSearchKind {
  movies(MediaKind.movie),
  shows(MediaKind.show),
  collections(MediaKind.collection),
  people(null),
  requestable(null);

  const NgSearchKind(this.mediaKind);

  /// Null for the kinds that are not a kind of title in the library.
  final MediaKind? mediaKind;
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
  List<MediaPerson> _people = const [];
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

  /// The results of one kind (titles; the people have [people]).
  List<TitleGroup> of(NgSearchKind kind) => _byKind[kind] ?? const [];

  /// The people found on the servers, best match first.
  List<MediaPerson> get people => _people;

  /// How many results [kind] has, people included.
  int count(NgSearchKind kind) => kind == NgSearchKind.people ? _people.length : of(kind).length;

  List<TitleGroup> get movies => of(NgSearchKind.movies);
  List<TitleGroup> get shows => of(NgSearchKind.shows);
  List<TitleGroup> get collections => of(NgSearchKind.collections);

  /// Every result: movies, then shows, then collections.
  List<TitleGroup> get all => [for (final kind in NgSearchKind.values) ...of(kind)];

  /// The count on the "All" tab.
  int get total {
    var sum = 0;
    for (final kind in NgSearchKind.values) {
      sum += count(kind);
    }
    return sum;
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
      _people = const [];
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
    // One source for the whole run: the screen may hand over a newer one meanwhile, and the people come from the
    // answer of the source that was asked for the titles.
    final asked = source;
    try {
      final items = await asked.search(term);
      if (epoch != _epoch || _disposed) return;
      // Split by kind first, then join copies, so a group never mixes kinds.
      _byKind = {
        for (final kind in NgSearchKind.values)
          if (kind.mediaKind != null)
            kind: _group([
              for (final item in items)
                if (item.kind == kind.mediaKind) item,
            ]),
      };
      _people = const [];
      _failed = false;
    } catch (error) {
      if (epoch != _epoch || _disposed) return;
      appLogger.w('NG global search failed', error: error);
      _byKind = const {};
      _people = const [];
      _failed = true;
      _searching = false;
      _notify();
      return;
    }
    if (asked is! NgSearchExtras) {
      _searching = false;
      _notify();
      return;
    }
    final NgSearchExtras extras = asked as NgSearchExtras;
    // The titles show at once; people and requestable titles join them when they arrive.
    _notify();
    final people = _best(() => extras.people(term), const <MediaPerson>[]);
    final requestable = _best<List<MediaItem>?>(() => extras.requestable(term), null);
    final found = await people;
    if (epoch != _epoch || _disposed) return;
    _people = found;
    _notify();
    final more = await requestable;
    if (epoch != _epoch || _disposed) return;
    if (more != null && more.isNotEmpty) {
      _byKind = {..._byKind, NgSearchKind.requestable: _group(more)};
    }
    _searching = false;
    _notify();
  }

  /// [run]'s answer, or [fallback] when it fails: an extra never fails the search.
  static Future<T> _best<T>(Future<T> Function() run, T fallback) async {
    try {
      return await run();
    } catch (error) {
      appLogger.w('NG global search extra failed', error: error);
      return fallback;
    }
  }

  static List<TitleGroup> _group(List<MediaItem> items) => items.isEmpty ? const [] : groupTitles(items);
}
