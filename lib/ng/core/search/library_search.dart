import 'dart:async';

import 'package:flutter/foundation.dart';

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

  Future<void> _run(int epoch) async {
    final term = _query.trim();
    try {
      final pages = await Future.wait([
        for (final library in subject.members)
          data.page(library, LibraryQuery(kind: library.kind, search: term, limit: limit)),
      ]);
      if (epoch != _epoch || _disposed) return;
      final items = <MediaItem>[for (final page in pages) ...page.items];
      _results = subject.isMerged
          ? groupTitles(items, roles: subject.roles)
          : [for (final item in items) TitleGroup.single(item, role: subject.roleOf(subject.primary))];
      _failed = false;
    } catch (error) {
      if (epoch != _epoch || _disposed) return;
      appLogger.w('NG library search failed', error: error);
      _results = const [];
      _failed = true;
    }
    _searching = false;
    _notify();
  }
}
