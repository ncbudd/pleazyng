import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../../i18n/strings.g.dart';
import '../../../navigation/main_screen_scope.dart';
import '../../../widgets/watched_indicator.dart';
import '../../core/music/ng_history_model.dart';
import '../debug/ng_legacy_detector.dart';
import '../kit/ng_buttons.dart';
import '../kit/ng_dialogs.dart';
import '../kit/ng_headers.dart';
import '../kit/ng_rows.dart';
import '../kit/ng_states.dart';
import '../onboarding/ng_onb_page.dart';
import '../theme/ng_tokens.dart';
import 'ng_history_actions.dart';
import 'ng_music_parts.dart';

/// "today, 9:12 PM", "yesterday", "Sunday" (inside a week) or a date.
String ngHistoryWhen(BuildContext context, DateTime when, {DateTime? now}) {
  final m = t.ng.b11.music;
  final today = now ?? NgClock.debugNow?.call() ?? DateTime.now();
  final local = when.toLocal();
  final days = DateTime(
    today.year,
    today.month,
    today.day,
  ).difference(DateTime(local.year, local.month, local.day)).inDays;
  final time = MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(local));
  if (days <= 0) return '${m.histToday}, $time';
  if (days == 1) return m.histYesterday;
  if (days < 7) return DateFormat.EEEE(Localizations.localeOf(context).toString()).format(local);
  return MaterialLocalizations.of(context).formatMediumDate(local);
}

/// The History page (`mus-09`): what this TV played, the server's history and the most played, with Play all again
/// and Clear. The data and the playing are Keith's (the source and the actions); this draws.
class NgHistoryPage extends StatefulWidget {
  const NgHistoryPage({
    super.key,
    required this.source,
    required this.actions,
    this.embedded = false,
    this.showClock = true,
    this.onClose,
  });

  final NgHistorySource source;
  final NgHistoryActions actions;

  /// Drawn in the shell beside the rail (no opaque backdrop, Left from the first column opens the rail).
  final bool embedded;
  final bool showClock;

  /// Closes the page (Back, in the shell the host runs it).
  final VoidCallback? onClose;

  @override
  State<NgHistoryPage> createState() => NgHistoryPageState();
}

class NgHistoryPageState extends State<NgHistoryPage> {
  static const double _tabsTop = 70;
  static const double _listTop = 116;
  static const double _rowHeight = 52;

  NgHistoryTab _tab = NgHistoryTab.thisTv;
  final Map<NgHistoryTab, FocusNode> _tabNodes = {for (final t in NgHistoryTab.values) t: FocusNode()};
  final FocusNode _firstRow = FocusNode(debugLabel: 'history-first-row');
  final FocusNode _playAllNode = FocusNode();
  final FocusNode _clearNode = FocusNode();
  final FocusNode _moreNode = FocusNode();
  final ScrollController _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    widget.source.addListener(_changed);
  }

  @override
  void dispose() {
    widget.source.removeListener(_changed);
    for (final n in [..._tabNodes.values, _firstRow, _playAllNode, _clearNode, _moreNode]) {
      n.dispose();
    }
    _scroll.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  NgHistorySnapshot get _snap => widget.source.snapshot;

  /// Where focus goes when the page opens or a Back step lands on it: the first row, or the tab when empty.
  void focusFirst() {
    if (_firstRow.context != null && _firstRow.canRequestFocus) {
      _firstRow.requestFocus();
    } else {
      _tabNodes[_tab]!.requestFocus();
    }
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (!widget.embedded || event is! KeyDownEvent || event.logicalKey != LogicalKeyboardKey.arrowLeft) {
      return KeyEventResult.ignored;
    }
    final moved = FocusManager.instance.primaryFocus?.focusInDirection(TraversalDirection.left) ?? false;
    if (!moved) MainScreenFocusScope.focusSidebarOf(context);
    return KeyEventResult.handled;
  }

  List<NgHistoryEntry> _entries(NgHistorySnapshot snap) => switch (_tab) {
    NgHistoryTab.thisTv => snap.thisTv.entries,
    NgHistoryTab.everywhere => snap.everywhere.entries,
    NgHistoryTab.mostPlayed => snap.mostPlayed,
  };

  NgHistoryList _list(NgHistorySnapshot snap) => switch (_tab) {
    NgHistoryTab.thisTv => snap.thisTv,
    NgHistoryTab.everywhere => snap.everywhere,
    NgHistoryTab.mostPlayed => snap.thisTv,
  };

  String _tabLabel(NgHistoryTab tab, NgHistorySnapshot snap) {
    final m = t.ng.b11.music;
    return switch (tab) {
      NgHistoryTab.thisTv => m.histThisTv,
      NgHistoryTab.everywhere => m.histEverywhere(
        server: snap.serverNames.isEmpty ? '' : snap.serverNames[snap.serverIndex].split(' · ').last,
      ),
      NgHistoryTab.mostPlayed => m.mostPlayed,
    };
  }

  Future<void> _clear() async {
    final m = t.ng.b11.music;
    final sure = await showNgConfirm(
      context,
      title: m.histClearTitle,
      body: m.histClearBody,
      confirmLabel: t.common.clear,
      keepLabel: t.common.cancel,
      destructive: true,
      confirmIcon: 'trash',
    );
    if (sure && mounted) await widget.source.clear();
  }

  Future<void> _more() async {
    final m = t.ng.b11.music;
    final snap = _snap;
    final options = <(String, String)>[
      if (snap.syncDevice != null) ('sync', m.histSyncWith(device: snap.syncDevice!)),
      if (snap.serverNames.length > 1) ('server', m.histServer),
    ];
    if (options.isEmpty) return;
    final pick = await showNgChoiceDialog<String>(context, title: m.more, options: options);
    if (!mounted || pick == null) return;
    if (pick == 'sync') {
      await widget.source.sync(context);
    } else if (pick == 'server') {
      final names = snap.serverNames;
      final index = await showNgChoiceDialog<int>(
        context,
        title: m.histServer,
        options: [for (var i = 0; i < names.length; i++) (i, names[i])],
      );
      if (index != null) await widget.source.selectServer(index);
    }
  }

  String _caption(BuildContext context, NgHistoryEntry e) {
    final artist = e.item.trackArtistTitle ?? '';
    final when = e.when == null || _tab == NgHistoryTab.mostPlayed ? '' : ngHistoryWhen(context, e.when!);
    return [artist, when].where((s) => s.isNotEmpty).join(' · ');
  }

  Widget _row(BuildContext context, NgHistorySnapshot snap, List<NgHistoryEntry> entries, int index) {
    final m = t.ng.b11.music;
    if (index == entries.length) {
      // The end of what is loaded: more of the history on OK (the page asks the source, which pages 50 at a time).
      return Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: NgRow(
          key: ValueKey('ng-history-more-$_tab'),
          label: m.histLoadingMore,
          height: _rowHeight,
          icon: 'down',
          end: _list(snap).loading ? NgRowEnd.spinner() : null,
          onPressed: () => unawaited(widget.source.more(_tab)),
        ),
      );
    }
    final e = entries[index];
    return widget.actions.decorate(
      context,
      e.item,
      Builder(
        builder: (rowContext) => Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: NgRow(
            key: ValueKey('ng-history-${e.key}'),
            label: e.item.displayTitle,
            caption: _caption(context, e),
            height: _rowHeight,
            autofocus: index == 0,
            focusNode: index == 0 ? _firstRow : null,
            leading: WatchedArtwork(
              item: e.item,
              child: NgMusicCover(
                path: e.item.thumbPath ?? e.item.parentThumbPath,
                serverId: e.item.serverId,
                size: 40,
                artwork: widget.actions.artworkFor(e.item),
              ),
            ),
            end: e.plays == null ? null : NgRowEnd.value(m.playsCount(n: e.plays!), chevron: false),
            onPressed: () => unawaited(widget.actions.play(context, _tab, e)),
            onMenu: () => widget.actions.showMenu(rowContext),
            onFocusChange: (focused) {
              if (focused && index >= entries.length - 4 && _list(snap).hasMore && !_list(snap).loading) {
                unawaited(widget.source.more(_tab));
              }
            },
          ),
        ),
      ),
    );
  }

  Widget _body(BuildContext context, NgHistorySnapshot snap) {
    final m = t.ng.b11.music;
    final list = _list(snap);
    final entries = _entries(snap);
    if (entries.isEmpty) {
      Widget block;
      if (list.failed) {
        block = NgStateBlock(
          icon: 'alert',
          kind: NgStateKind.error,
          title: m.failed,
          actions: [NgPill(label: t.common.retry, autofocus: true, onPressed: () => unawaited(widget.source.reload()))],
        );
      } else if (list.loading) {
        block = NgStateBlock(icon: 'clock', title: m.loading);
      } else {
        block = NgStateBlock(
          icon: 'clock',
          title: _tab == NgHistoryTab.mostPlayed ? m.histEmptyMost : t.musicTools.noHistory,
        );
      }
      return Padding(padding: const EdgeInsets.only(top: 36), child: block);
    }
    final extra = _tab != NgHistoryTab.mostPlayed && list.hasMore ? 1 : 0;
    return ListView.builder(
      controller: _scroll,
      clipBehavior: Clip.hardEdge,
      // ignore: deprecated_member_use
      cacheExtent: _rowHeight * 10,
      itemExtent: _rowHeight + 4,
      itemCount: entries.length + extra,
      padding: const EdgeInsets.only(top: 6, bottom: 60),
      itemBuilder: (context, index) => _row(context, snap, entries, index),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final m = t.ng.b11.music;
    final snap = _snap;
    final left = widget.embedded ? tokens.contentLeft - tokens.railRestWidth : tokens.contentLeft;
    final tabs = [
      NgHistoryTab.thisTv,
      if (snap.serverNames.isNotEmpty) NgHistoryTab.everywhere,
      NgHistoryTab.mostPlayed,
    ];
    if (!tabs.contains(_tab)) _tab = NgHistoryTab.thisTv;
    final count = snap.thisTv.entries.length;
    final headline = count == 0 ? null : (snap.thisTv.hasMore ? m.histSongsMore(n: count) : m.histSongs(n: count));
    final entries = _entries(snap);
    final canMore = snap.syncDevice != null || snap.serverNames.length > 1;
    return NgSurface(
      name: 'music-history',
      child: Material(
        type: widget.embedded ? MaterialType.transparency : MaterialType.canvas,
        color: widget.embedded ? null : tokens.base,
        child: Focus(
          canRequestFocus: false,
          skipTraversal: true,
          onKeyEvent: _onKey,
          child: FocusTraversalGroup(
            policy: ReadingOrderTraversalPolicy(),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned(
                  left: left,
                  top: 20,
                  right: tokens.contentRightInset + (widget.showClock ? 78.0 : 0.0),
                  child: NgPageTitle(m.histTitle, count: headline),
                ),
                if (widget.showClock) const Positioned(top: 27, right: 48, child: NgClock()),
                Positioned(
                  left: left,
                  top: _tabsTop,
                  right: tokens.contentRightInset,
                  child: Row(
                    children: [
                      for (final tab in tabs) ...[
                        NgTab(
                          key: ValueKey('ng-history-tab-$tab'),
                          label: _tabLabel(tab, snap),
                          chosen: tab == _tab,
                          focusNode: _tabNodes[tab],
                          onSelected: () => setState(() => _tab = tab),
                        ),
                        const SizedBox(width: 18),
                      ],
                      const Spacer(),
                      NgPill(
                        label: m.histPlayAll,
                        icon: 'play',
                        focusNode: _playAllNode,
                        enabled: entries.isNotEmpty,
                        onPressed: () => unawaited(widget.actions.playAll(context, _tab, entries)),
                      ),
                      const SizedBox(width: 10),
                      NgPill(
                        label: t.common.clear,
                        icon: 'trash',
                        focusNode: _clearNode,
                        enabled: snap.thisTv.entries.isNotEmpty,
                        onPressed: () => unawaited(_clear()),
                      ),
                      if (canMore) ...[
                        const SizedBox(width: 10),
                        NgPill(label: m.more, icon: 'more', focusNode: _moreNode, onPressed: () => unawaited(_more())),
                      ],
                    ],
                  ),
                ),
                Positioned(
                  left: left,
                  right: tokens.contentRightInset,
                  top: _listTop,
                  bottom: 40,
                  child: _body(context, snap),
                ),
                Positioned(
                  left: left,
                  bottom: 14,
                  child: IgnorePointer(child: NgKeyHints([('OK', m.histHintOk), (m.holdOk, m.histHintHold)])),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
