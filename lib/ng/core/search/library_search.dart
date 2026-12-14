import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../services/library_query_translator.dart';
import '../../../media/media_library.dart';
import '../../../media/library_query.dart';
import '../../../media/media_item.dart';
import '../../../utils/app_logger.dart';
import '../library/ng_browse_model.dart';
import '../library/ng_library_data.dart';
import '../titles/title_group.dart';
import '../titles/title_grouper.dart';

/// Search inside one library or merged group (S2 search-scoped.png; Plex `title=`, Jellyfin `SearchTerm` with the
/// library as parent). Typing waits [debounce] before searching; queries under [minChars] show nothing; a slower
/// answer for an older query is dropped. A merged group searches every member and joins copies of one film into
/// one result.
class NgLibrarySearch extends ChangeNotifier {
  NgLibrarySearch({
    required this.data,
    required this.subject,
    this.debounce = const Duration(milliseconds: 500),
    this.minChars = 1,
    this.limit = 60,
  });

  final NgLibraryData data;
  final NgLibrarySubject subject;
  final Duration debounce;
  final int minChars;
  final int limit;

  String _query = '';
  List<TitleGroup> _results = const [];
  List<LibraryFilter> _filters = const [];
  List<LibraryFilter> get filters => _filters;
  final _byMember = <String, List<MediaItem>>{};
  final _unavailable = <String, MediaLibrary>{};
  Iterable<MediaLibrary> get unavailable => _unavailable.values;

  void applyFilters(List<LibraryFilter> filters) {
    _filters = List.unmodifiable(filters);
    _byMember.clear();
    _results = const [];
    _unavailable.clear();
    setQuery(_query, immediate: true);
  }

  void retry() {
    if (_searching || _unavailable.isEmpty) return;
    _searching = true;
    _notify();
    unawaited(_run(++_epoch, retry: true));
  }

  bool _searching = false;
  bool _failed = false;
  Timer? _timer;
  int _epoch = 0;
  bool _disposed = false;

  String get query => _query;
  List<TitleGroup> get results => _results;
  bool get isSearching => _searching;
  bool get failed => _failed;

  /// Whether the query is long enough to have been searched.
  bool get hasQuery => _query.trim().length >= minChars;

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
    if (text.trim() != _query.trim()) {
      _unavailable.clear();
      _byMember.clear();
      _failed = false;
      _results = const [];
    }
    _query = text;
    _timer?.cancel();
    final epoch = ++_epoch;
    if (!hasQuery) {
      _results = const [];
      _searching = false;
      _failed = false;
      _notify();
      return;
    }
    _searching = true;
    _notify();
    if (immediate) {
      unawaited(_run(epoch));
    } else {
      _timer = Timer(debounce, () => unawaited(_run(epoch)));
    }
  }

  Future<void> _run(int epoch, {bool retry = false}) async {
    final term = _query.trim();
    final members = retry ? _unavailable.values.toList() : subject.members;
    bool current() => epoch == _epoch && !_disposed;
    Future<void> load(MediaLibrary library) async {
      final items = <MediaItem>[];
      final key = library.globalKey;
      try {
        while (current()) {
          final query = libraryQueryFromSelection(
            clauses: _filters,
            libraryKind: library.kind,
            search: term,
            offset: items.length,
            limit: limit,
          );
          final page = await data.page(library, query).timeout(const Duration(seconds: 30));
          if (!current()) return;
          if (page.items.isEmpty) break;
          if (items.isNotEmpty && page.offset != items.length && items.first.globalKey == page.items.first.globalKey) {
            throw const FormatException('Repeated search page');
          }
          items.addAll(page.items);
          if (items.length >= page.totalCount) break;
        }
        _unavailable.remove(key);
        _byMember[key] = items;
      } catch (error) {
        if (!current()) return;
        appLogger.w('NG library search failed', error: error);
        _unavailable[key] = library;
        if (items.length > (_byMember[key]?.length ?? 0)) _byMember[key] = items;
      }
    }

    await Future.wait(members.map(load));
    if (!current()) return;
    final all = <MediaItem>[for (final l in subject.members) ...?_byMember[l.globalKey]];
    _results = subject.isMerged
        ? groupTitles(all, roles: subject.roles)
        : [for (final item in all) TitleGroup.single(item, role: subject.roleOf(subject.primary))];
    _failed = _unavailable.length == subject.members.length && all.isEmpty;
    _searching = false;
    _notify();
  }
}
