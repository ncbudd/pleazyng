import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../media/media_item.dart';
import '../../../media/media_kind.dart';
import '../../core/music/ng_history_model.dart';
import '../../core/music/ng_music_library.dart';
import '../../core/music/ng_speakers_model.dart';
import '../music/ng_history_actions.dart';
import '../music/ng_speakers_panel.dart';
import '../../core/music/ng_music_model.dart';
import '../focus/ng_focus_scope.dart';
import '../music/ng_music_home.dart';
import '../music/ng_music_home_actions.dart';
import '../shell/ng_rail_entries.dart';
import '../shell/ng_shell_frame.dart';
import '../../core/memory/ng_memory_store.dart';

/// Debug-only (`--dart-define=NG_PREVIEW=music`, or `music` in the NG_PREVIEW=file switch): the Music page as a
/// rail destination, with made-up albums, artists and stations and no server. Nothing plays; every command only
/// logs. For profiles that have no music library.
class NgMusicPreview extends StatefulWidget {
  const NgMusicPreview({super.key});

  @override
  State<NgMusicPreview> createState() => _NgMusicPreviewState();
}

class _NgMusicPreviewState extends State<NgMusicPreview> {
  final _frame = GlobalKey<NgShellFrameState>();
  final _home = GlobalKey<NgMusicHomeScreenState>();
  final _memory = NgRouteMemory();
  final _source = _PreviewHome();
  final _library = _PreviewLibrary();
  final _history = _PreviewHistory();

  static const _entries = [
    NgRailEntry(id: 'tab:discover', action: NgRailAction.tab, label: 'Home', icon: Symbols.home_rounded),
    NgRailEntry(id: 'music', action: NgRailAction.music, label: 'Music', icon: Symbols.library_music_rounded),
    NgRailEntry(id: 'tab:search', action: NgRailAction.tab, label: 'Search', icon: Symbols.search_rounded),
  ];

  @override
  void dispose() {
    _source.dispose();
    _library.dispose();
    _history.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.black,
    child: NgFocusScope(
      memory: _memory,
      child: NgShellFrame(
        key: _frame,
        entries: _entries,
        currentEntryId: 'music',
        homeEntryId: 'tab:discover',
        content: NgMusicHomeScreen(
          key: _home,
          embedded: true,
          source: _source,
          actions: const _PreviewActions(),
          library: _library,
          history: _history,
          historyActions: _PreviewHistoryActions(),
        ),
        onChoose: (_) {},
        onGoHome: () => Navigator.of(context).maybePop(),
        onBackAtHome: () => Navigator.of(context).maybePop(),
        onContentNeedsFocus: () => _home.currentState?.focusActiveTabIfReady(),
        profileMenuTitle: 'Preview',
        profileMenu: () => const [],
        selectLibrary: (_) {},
        openSettings: () {},
      ),
    ),
  );
}

class _PreviewActions extends NgMusicHomeActions {
  const _PreviewActions();

  @override
  Future<void> openTool(BuildContext context, NgMusicTool tool) async {
    if (tool == NgMusicTool.speakers) await showNgSpeakers(context, source: _PreviewSpeakers());
  }
}

NgMusicCard _card(String key, String title, String? sub, NgMusicCardKind kind) =>
    NgMusicCard(key: key, title: title, subtitle: sub, kind: kind, onOpen: (context) async {});

class _PreviewHome extends ChangeNotifier implements NgMusicHomeSource {
  @override
  final NgMusicHomeSnapshot snapshot = NgMusicHomeSnapshot(
    headline: '420 albums on a made-up server',
    shelves: const [NgMusicShelf(id: 'recent', title: 'Jump back in', hidden: false)],
    rows: [
      NgMusicRow(
        id: 'recent',
        title: 'Jump back in',
        cards: [for (var i = 1; i <= 9; i++) _card('a$i', 'Example album $i', 'Example Artist', NgMusicCardKind.album)],
      ),
      NgMusicRow(
        id: 'stations',
        title: 'Stations for you',
        cards: [
          for (final s in ['Sunday morning', 'Deep cuts', '1970s']) _card(s, s, 'Station', NgMusicCardKind.station),
        ],
      ),
    ],
  );

  @override
  Future<void> reload() async {}

  @override
  Future<void> moveShelf(String id, int delta) async {}

  @override
  Future<void> toggleShelf(String id) async {}

  @override
  Future<void> setChart({int? days, NgMusicChartBy? by}) async {}
}

class _PreviewLibrary extends ChangeNotifier implements NgMusicLibrarySource {
  @override
  NgLibraryView view = NgLibraryView.albums;
  @override
  String? letter;
  @override
  int libraryIndex = 0;

  @override
  bool get hasLibrary => true;
  @override
  bool get loading => false;
  @override
  bool get failed => false;
  @override
  int get count => 60;
  @override
  List<String> get libraryNames => const ['Music'];

  @override
  NgLibraryEntry? entryAt(int index) {
    if (index >= count) return null;
    final (title, sub, kind) = switch (view) {
      NgLibraryView.artists => ('Example artist ${index + 1}', null, NgMusicCardKind.artist),
      NgLibraryView.songs => ('Example song ${index + 1}', 'Example Artist', NgMusicCardKind.track),
      NgLibraryView.playlists => ('Example playlist ${index + 1}', 'Playlist', NgMusicCardKind.playlist),
      _ => ('Example album ${index + 1}', 'Example Artist', NgMusicCardKind.album),
    };
    return NgLibraryEntry(card: _card('k$index', title, sub, kind));
  }

  @override
  Future<void> setView(NgLibraryView v) async {
    view = v;
    letter = null;
    notifyListeners();
  }

  @override
  Future<void> setLetter(String? l) async {
    letter = l;
    notifyListeners();
  }

  @override
  Future<void> selectLibrary(int i) async {}

  @override
  Future<void> reload() async {}
}

class _PreviewSpeakers extends ChangeNotifier implements NgSpeakersSource {
  @override
  NgSpeakersSnapshot get snapshot => const NgSpeakersSnapshot(
    loading: false,
    canCast: true,
    speakers: [
      NgSpeaker(id: 'this', name: 'This TV', kind: NgSpeakerKind.thisDevice, chosen: true),
      NgSpeaker(id: 'a:1', name: 'Example kitchen display', kind: NgSpeakerKind.nearby, detail: 'Android'),
      NgSpeaker(id: 'a:2', name: 'Example desktop', kind: NgSpeakerKind.remembered, detail: 'Linux'),
    ],
  );

  @override
  Future<void> reload() async {}
  @override
  Future<void> choose(BuildContext context, NgSpeaker speaker) async {}
  @override
  Future<void> forget(NgSpeaker speaker) async {}
  @override
  Future<void> cast(BuildContext context) async {}
  @override
  Future<void> sync(BuildContext context) async {}
  @override
  Future<void> advanced(BuildContext context) async {}
}

class _PreviewHistory extends ChangeNotifier implements NgHistorySource {
  static NgHistoryEntry _e(int i, int plays, Duration ago) => NgHistoryEntry(
    key: 'h$i',
    item: MediaItem.plex(id: 'h$i', kind: MediaKind.track, title: 'Example song $i', originalTitle: 'Example Artist'),
    when: DateTime.now().subtract(ago),
    plays: plays,
  );

  late final List<NgHistoryEntry> _entries = [for (var i = 1; i <= 12; i++) _e(i, 14 - i, Duration(hours: i * 7))];

  @override
  NgHistorySnapshot get snapshot => NgHistorySnapshot(
    thisTv: NgHistoryList(entries: _entries),
    everywhere: NgHistoryList(entries: _entries.take(6).toList()),
    mostPlayed: _entries,
    serverNames: const ['Music · Made-up server'],
    syncDevice: 'Example phone',
  );

  @override
  Future<void> reload() async {}
  @override
  Future<void> more(NgHistoryTab tab) async {}
  @override
  Future<void> selectServer(int index) async {}
  @override
  Future<void> sync(BuildContext context) async {}
  @override
  Future<void> clear() async {}
}

class _PreviewHistoryActions extends NgHistoryActions {
  @override
  Future<void> play(BuildContext context, NgHistoryTab tab, NgHistoryEntry entry) async {}
  @override
  Future<void> playAll(BuildContext context, NgHistoryTab tab, List<NgHistoryEntry> entries) async {}
}
