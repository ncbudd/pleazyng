import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../i18n/strings.g.dart';
import '../../../profiles/active_profile_provider.dart';
import '../../../services/music/music_experience.dart';
import '../../../services/music/music_search_history.dart';
import '../../../utils/app_logger.dart';
import '../kit/ng_dialogs.dart';

/// All TV search screens share the classic search history of the signed-in
/// profile. While the store is unavailable, retain queries only on this page.
mixin NgSearchHistory<T extends StatefulWidget> on State<T> {
  MusicSearchHistory? _history;
  String? _profile;
  bool _bound = false;
  int _epoch = 0;
  List<String> recentQueries = const [];
  String? _lastRecorded;
  void resetSearchProfile();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final store = context.watch<MusicExperience?>()?.store;
    final profile = context.watch<ActiveProfileProvider?>()?.activeId;
    final active = profile == null || store?.profileId == profile ? store : null;
    if (_bound && profile == _profile && identical(active, _history?.store)) return;
    final reset = _bound;
    _bound = true;
    _profile = profile;
    _lastRecorded = null;
    _history = active == null ? null : MusicSearchHistory(active);
    recentQueries = const [];
    if (reset) resetSearchProfile();
    unawaited(_sync());
  }

  Future<void> _sync({String? add, String? remove, bool clear = false}) async {
    final epoch = ++_epoch;
    final history = _history;
    if (history == null) return;
    try {
      if (add != null) await history.record(add);
      if (remove != null) await history.remove(remove);
      if (clear) await history.clear();
      final values = await history.load();
      if (mounted && epoch == _epoch) setState(() => recentQueries = values);
    } catch (error, stack) {
      appLogger.w('Search history unavailable', error: error, stackTrace: stack);
    }
  }

  void rememberSearch(String value) {
    final query = value.trim();
    if (query.isEmpty || query.length > MusicSearchHistory.maxQueryLength || query == _lastRecorded) return;
    _lastRecorded = query;
    recentQueries = [
      query,
      ...recentQueries.where((q) => q.toLowerCase() != query.toLowerCase()),
    ].take(MusicSearchHistory.limit).toList();
    unawaited(_sync(add: query));
  }

  void searchTextChanged(String text) {
    if (text.trim() != _lastRecorded) _lastRecorded = null;
  }

  Future<void> manageSearchHistory(ValueChanged<String> pick) async {
    final before = _profile;
    final values = recentQueries;
    final index = await showNgChoiceSheet<int>(
      context,
      title: t.ng.recentSearches,
      options: [for (var i = 0; i < values.length; i++) (i, values[i]), (-1, t.common.clear)],
    );
    if (!mounted || index == null || before != _profile) return;
    final query = index < 0 ? null : values[index];
    final action = await showNgChoiceDialog<int>(
      context,
      title: query ?? t.ng.recentSearches,
      options: [
        if (query != null) (0, t.common.search),
        (1, query == null ? t.common.clear : t.common.delete),
        (2, t.common.cancel),
      ],
    );
    if (!mounted || before != _profile) return;
    if (action == 0 && query != null) pick(query);
    if (action != 1) return;
    setState(() => recentQueries = query == null ? const [] : recentQueries.where((q) => q != query).toList());
    await _sync(remove: query, clear: query == null);
  }
}
