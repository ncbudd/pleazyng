import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../i18n/strings.g.dart';
import '../../media/media_item.dart';
import '../../navigation/tv_screen_hooks.dart';
import '../../navigation/ui_hooks.dart';
import '../../services/music/music_account_scope.dart';
import '../../services/music/music_experience.dart';

class MusicReconciliationScreen extends StatefulWidget {
  const MusicReconciliationScreen({super.key});
  @override
  State<MusicReconciliationScreen> createState() => _MusicReconciliationScreenState();
}

class _MusicReconciliationScreenState extends State<MusicReconciliationScreen> {
  late final MusicExperience _experience = context.read<MusicExperience>();
  List<Map<String, dynamic>> _conflicts = [];
  (int, String)? _cursor;
  bool _busy = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool more = false, bool synchronize = true}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      if (!more && synchronize) await _experience.ratings.sync();
      final page = await _experience.store.documentPage('ratingConflict', limit: 50, after: more ? _cursor : null);
      if (!mounted || !_experience.store.active) return;
      setState(() {
        _conflicts = more ? [..._conflicts, ...page.entries] : page.entries;
        _cursor = page.cursor;
      });
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resolve(Map<String, dynamic> conflict, bool keepLocal) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _failed = false;
    });
    var resolved = false;
    try {
      resolved = await _experience.ratings.resolveConflict(
        conflict['id'] as String,
        conflict['revision'] as String,
        keepLocal: keepLocal,
      );
    } catch (_) {
      resolved = false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!mounted) return;
    await _load(synchronize: false);
    if (mounted && !resolved) setState(() => _failed = true);
  }

  String _value(Object? value) => switch (value) {
    true => t.common.yes,
    false => t.common.no,
    null => t.musicTools.missing,
    _ => value.toString(),
  };

  /// The conflicts as rows of the TV front end's list page: one row per side to keep.
  TvListPageRequest _tvPage() {
    final rows = <TvListRow>[];
    for (final conflict in _conflicts) {
      try {
        final item = MediaItem.fromJson(Map<String, dynamic>.from(conflict['item'] as Map));
        final client = _experience.clientFor(item);
        if (client == null || musicAccountScope(client) != conflict['scope']) continue;
        final kind = conflict['kind'] == 'rating' ? t.libraries.sortLabels.userRating : t.rateSheet.favorite;
        rows.add(
          TvListRow(
            icon: 'check',
            label: item.displayTitle,
            caption: '$kind · ${t.fileSources.useLocal}',
            value: _value(conflict['value']),
            onPressed: _busy ? null : () => unawaited(_resolve(conflict, true)),
          ),
        );
        rows.add(
          TvListRow(
            icon: 'server',
            label: item.displayTitle,
            caption: '$kind · ${t.fileSources.useRemote}',
            value: _value(conflict['remote']),
            onPressed: _busy ? null : () => unawaited(_resolve(conflict, false)),
          ),
        );
      } on FormatException {
        continue;
      } on TypeError {
        continue;
      }
    }
    return TvListPageRequest(
      name: 'music-reconciliation',
      title: t.homeLayout.sync,
      sections: [
        TvListSection(
          rows: [
            TvListRow(
              icon: 'refresh',
              label: t.common.refresh,
              onPressed: _busy ? null : () => unawaited(_load()),
              caption: _failed ? t.musicExperience.error : null,
            ),
            if (_busy) TvListRow(icon: 'clock', label: t.common.loading),
            if (!_busy && rows.isEmpty) TvListRow(icon: 'check', label: t.fileSources.empty),
          ],
        ),
        if (rows.isNotEmpty) TvListSection(rows: rows),
        if (_cursor != null)
          TvListSection(
            rows: [
              TvListRow(
                icon: 'down',
                label: t.fileSources.loadMore,
                onPressed: _busy ? null : () => unawaited(_load(more: true)),
              ),
            ],
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final ng = UiHooks.tvScreens?.listPage?.call(context, _tvPage());
    if (ng != null) return ng;
    return _classic(context);
  }

  Widget _classic(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(t.homeLayout.sync),
      actions: [TextButton(onPressed: _busy ? null : _load, child: Text(t.common.refresh))],
    ),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (_busy) const LinearProgressIndicator(),
        if (_failed) Text(t.musicExperience.error),
        for (final conflict in _conflicts) ..._card(conflict),
        if (_cursor != null)
          TextButton(onPressed: _busy ? null : () => _load(more: true), child: Text(t.fileSources.loadMore)),
        if (!_busy && _conflicts.isEmpty) Text(t.fileSources.empty),
      ],
    ),
  );

  List<Widget> _card(Map<String, dynamic> conflict) {
    try {
      final item = MediaItem.fromJson(Map<String, dynamic>.from(conflict['item'] as Map));
      final client = _experience.clientFor(item);
      if (client == null || musicAccountScope(client) != conflict['scope']) return [];
      return [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(item.displayTitle, style: Theme.of(context).textTheme.titleMedium),
                Text(conflict['kind'] == 'rating' ? t.libraries.sortLabels.userRating : t.rateSheet.favorite),
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    OutlinedButton(
                      onPressed: _busy ? null : () => _resolve(conflict, true),
                      child: Text('${t.fileSources.useLocal}: ${_value(conflict['value'])}'),
                    ),
                    FilledButton.tonal(
                      onPressed: _busy ? null : () => _resolve(conflict, false),
                      child: Text('${t.fileSources.useRemote}: ${_value(conflict['remote'])}'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ];
    } on FormatException {
      return [];
    } on TypeError {
      return [];
    }
  }
}
