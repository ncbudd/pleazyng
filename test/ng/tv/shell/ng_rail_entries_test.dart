import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/media_library.dart';
import 'package:plezy/navigation/navigation_tabs.dart';
import 'package:plezy/ng/tv/shell/ng_rail_entries.dart';

NgRailVocabulary _testVocabulary() => NgRailVocabulary(
  libraryIcon: (_) => Icons.folder,
  music: 'Music',
  musicIcon: Icons.music_note,
  findNext: 'Find your next',
  findNextIcon: Icons.explore,
  nowPlaying: 'Now playing',
  nowPlayingIcon: Icons.play_arrow,
  reconnect: 'Reconnect',
  reconnectIcon: Icons.refresh,
  profileLabel: 'Profile',
  profileIcon: Icons.person,
);

MediaLibrary _library({
  required String id,
  required String title,
  required MediaKind kind,
  String? serverId = 's1',
  String? serverName = 'Server One',
  MediaBackend backend = MediaBackend.plex,
}) => MediaLibrary(id: id, backend: backend, title: title, kind: kind, serverId: serverId, serverName: serverName);

String _tabLabel(List<NavigationTab> tabs, NavigationTabId id) => tabs.firstWhere((tab) => tab.id == id).getLabel();

void main() {
  group('buildNgRailEntries', () {
    test('orders online entries with music, visible optional tabs, and bottom group', () {
      final visibleTabs = NavigationTab.getVisibleTabs(
        isOffline: false,
        hasLiveTv: true,
        hasExplore: true,
        hasRequests: true,
      );
      final libraries = [
        _library(id: 'm1', title: 'Movies', kind: MediaKind.movie, serverId: 's1'),
        _library(id: 's1', title: 'TV Shows', kind: MediaKind.show, serverId: 's1'),
        _library(id: 'a1', title: 'Albums', kind: MediaKind.artist, serverId: 's1'),
      ];

      final entries = buildNgRailEntries(
        visibleTabs: visibleTabs,
        libraries: libraries,
        groupByServer: false,
        isOffline: false,
        hasNowPlaying: false,
        words: _testVocabulary(),
      );

      expect(entries.map((e) => e.id).toList(), [
        'tab:discover',
        'tab:search',
        'library:s1:m1',
        'library:s1:s1',
        'library:s1:a1',
        'music',
        'tab:liveTv',
        'tab:explore',
        'find-next',
        'tab:requests',
        'tab:downloads',
        'tab:settings',
        'profile',
      ]);
      expect(entries.map((e) => e.action).toList(), [
        NgRailAction.tab,
        NgRailAction.tab,
        NgRailAction.library,
        NgRailAction.library,
        NgRailAction.library,
        NgRailAction.music,
        NgRailAction.tab,
        NgRailAction.tab,
        NgRailAction.findNext,
        NgRailAction.tab,
        NgRailAction.tab,
        NgRailAction.tab,
        NgRailAction.profile,
      ]);
      expect(entries.map((e) => e.tab).toList(), [
        NavigationTabId.discover,
        NavigationTabId.search,
        NavigationTabId.libraries,
        NavigationTabId.libraries,
        NavigationTabId.libraries,
        null,
        NavigationTabId.liveTv,
        NavigationTabId.explore,
        null,
        NavigationTabId.requests,
        NavigationTabId.downloads,
        NavigationTabId.settings,
        null,
      ]);
      expect(entries.map((e) => e.label).toList(), [
        _tabLabel(visibleTabs, NavigationTabId.discover),
        _tabLabel(visibleTabs, NavigationTabId.search),
        'Movies',
        'TV Shows',
        'Albums',
        'Music',
        _tabLabel(visibleTabs, NavigationTabId.liveTv),
        _tabLabel(visibleTabs, NavigationTabId.explore),
        'Find your next',
        _tabLabel(visibleTabs, NavigationTabId.requests),
        _tabLabel(visibleTabs, NavigationTabId.downloads),
        _tabLabel(visibleTabs, NavigationTabId.settings),
        'Profile',
      ]);
      expect(entries.where((e) => e.bottom).map((e) => e.id).toList(), ['tab:settings', 'profile']);
      expect(entries.where((e) => !e.bottom).length, entries.length - 2);
    });

    test('omits hidden optional tabs when not visible', () {
      final visibleTabs = NavigationTab.getVisibleTabs(isOffline: false);
      final entries = buildNgRailEntries(
        visibleTabs: visibleTabs,
        libraries: [_library(id: 'm1', title: 'Movies', kind: MediaKind.movie, serverId: 's1')],
        groupByServer: false,
        isOffline: false,
        hasNowPlaying: false,
        words: _testVocabulary(),
      );

      expect(entries.map((e) => e.id).toList(), [
        'tab:discover',
        'tab:search',
        'library:s1:m1',
        'find-next',
        'tab:downloads',
        'tab:settings',
        'profile',
      ]);
    });

    test('omits music entry when no artist library is present', () {
      final visibleTabs = NavigationTab.getVisibleTabs(isOffline: false);
      final libraries = [
        _library(id: 'm1', title: 'Movies', kind: MediaKind.movie, serverId: 's1'),
        _library(id: 's1', title: 'TV Shows', kind: MediaKind.show, serverId: 's1'),
      ];

      final entries = buildNgRailEntries(
        visibleTabs: visibleTabs,
        libraries: libraries,
        groupByServer: false,
        isOffline: false,
        hasNowPlaying: false,
        words: _testVocabulary(),
      );

      expect(entries.any((e) => e.action == NgRailAction.music), isFalse);
      expect(entries.any((e) => e.id == 'music'), isFalse);
    });

    test('places reconnect first and omits music and find-next when offline', () {
      final visibleTabs = NavigationTab.getVisibleTabs(isOffline: true);
      final libraries = [
        _library(id: 'm1', title: 'Movies', kind: MediaKind.movie, serverId: 's1'),
        _library(id: 'a1', title: 'Albums', kind: MediaKind.artist, serverId: 's1'),
      ];

      final entries = buildNgRailEntries(
        visibleTabs: visibleTabs,
        libraries: libraries,
        groupByServer: false,
        isOffline: true,
        hasNowPlaying: false,
        words: _testVocabulary(),
      );

      expect(entries.first.id, 'reconnect');
      expect(entries.first.action, NgRailAction.reconnect);
      expect(entries.first.tab, isNull);
      expect(entries.first.label, 'Reconnect');
      expect(entries.any((e) => e.action == NgRailAction.music), isFalse);
      expect(entries.any((e) => e.action == NgRailAction.findNext), isFalse);
      expect(entries.map((e) => e.id).toList(), ['reconnect', 'tab:downloads', 'tab:settings', 'profile']);
    });

    test('inserts non-focusable server headers only when grouping multiple servers', () {
      final visibleTabs = NavigationTab.getVisibleTabs(isOffline: false);
      final multiServerLibraries = [
        _library(id: 'm1', title: 'Movies', kind: MediaKind.movie, serverId: 'srv-1', serverName: 'Alpha'),
        _library(id: 'sh1', title: 'Shows', kind: MediaKind.show, serverId: 'srv-2', serverName: 'Beta'),
        _library(id: 'a1', title: 'Music Lib', kind: MediaKind.artist, serverId: 'srv-1', serverName: 'Alpha'),
      ];

      final grouped = buildNgRailEntries(
        visibleTabs: visibleTabs,
        libraries: multiServerLibraries,
        groupByServer: true,
        isOffline: false,
        hasNowPlaying: false,
        words: _testVocabulary(),
      );

      final headers = grouped.where((e) => e.action == NgRailAction.serverHeader).toList();
      expect(headers, hasLength(2));
      expect(headers.every((e) => !e.focusable), isTrue);
      expect(headers.map((e) => (id: e.id, label: e.label, tab: e.tab)).toList(), [
        (id: 'server:srv-1', label: 'Alpha', tab: null),
        (id: 'server:srv-2', label: 'Beta', tab: null),
      ]);
      expect(grouped.map((e) => e.id).toList(), [
        'tab:discover',
        'tab:search',
        'server:srv-1',
        'library:srv-1:m1',
        'library:srv-1:a1',
        'server:srv-2',
        'library:srv-2:sh1',
        'music',
        'find-next',
        'tab:downloads',
        'tab:settings',
        'profile',
      ]);

      final singleServer = buildNgRailEntries(
        visibleTabs: visibleTabs,
        libraries: [
          _library(id: 'm1', title: 'Movies', kind: MediaKind.movie, serverId: 'srv-1', serverName: 'Alpha'),
          _library(id: 'sh1', title: 'Shows', kind: MediaKind.show, serverId: 'srv-1', serverName: 'Alpha'),
        ],
        groupByServer: true,
        isOffline: false,
        hasNowPlaying: false,
        words: _testVocabulary(),
      );

      expect(singleServer.any((e) => e.action == NgRailAction.serverHeader), isFalse);
    });

    test('adds now-playing entry right after search when hasNowPlaying is true', () {
      final visibleTabs = NavigationTab.getVisibleTabs(isOffline: false);
      final libraries = [_library(id: 'm1', title: 'Movies', kind: MediaKind.movie, serverId: 's1')];

      final withNowPlaying = buildNgRailEntries(
        visibleTabs: visibleTabs,
        libraries: libraries,
        groupByServer: false,
        isOffline: false,
        hasNowPlaying: true,
        words: _testVocabulary(),
      );

      final searchIndex = withNowPlaying.indexWhere((e) => e.tab == NavigationTabId.search);
      final nowPlayingEntry = withNowPlaying[searchIndex + 1];
      expect(nowPlayingEntry.id, 'now-playing');
      expect(nowPlayingEntry.action, NgRailAction.nowPlaying);
      expect(nowPlayingEntry.tab, isNull);
      expect(nowPlayingEntry.label, 'Now playing');

      final withoutNowPlaying = buildNgRailEntries(
        visibleTabs: visibleTabs,
        libraries: libraries,
        groupByServer: false,
        isOffline: false,
        hasNowPlaying: false,
        words: _testVocabulary(),
      );
      expect(withoutNowPlaying.any((e) => e.action == NgRailAction.nowPlaying), isFalse);
    });

    test('strips slashes from library entry id while keeping original globalKey in libraryKey', () {
      final visibleTabs = NavigationTab.getVisibleTabs(isOffline: false);
      final slashed = _library(
        id: 'sections/42',
        title: 'Anime',
        kind: MediaKind.show,
        serverId: 'srv-1',
        backend: MediaBackend.jellyfin,
      );

      final entries = buildNgRailEntries(
        visibleTabs: visibleTabs,
        libraries: [slashed],
        groupByServer: false,
        isOffline: false,
        hasNowPlaying: false,
        words: _testVocabulary(),
      );

      final entry = entries.singleWhere((e) => e.action == NgRailAction.library);
      expect(entry.id, 'library:srv-1:sections_42');
      expect(entry.id.contains('/'), isFalse);
      expect(entry.libraryKey, slashed.globalKey);
      expect(entry.libraryKey, 'srv-1:sections/42');
      expect(entry.tab, NavigationTabId.libraries);
      expect(entry.label, 'Anime');
    });
  });

  group('currentNgRailEntryId', () {
    test('returns matching library entry, tab entry, or null when absent', () {
      final visibleTabs = NavigationTab.getVisibleTabs(isOffline: false);
      final entries = buildNgRailEntries(
        visibleTabs: visibleTabs,
        libraries: [
          _library(id: 'm1', title: 'Movies', kind: MediaKind.movie, serverId: 's1'),
          _library(id: 'sections/42', title: 'Anime', kind: MediaKind.show, serverId: 's1'),
        ],
        groupByServer: false,
        isOffline: false,
        hasNowPlaying: false,
        words: _testVocabulary(),
      );

      expect(currentNgRailEntryId(entries, tab: NavigationTabId.libraries, libraryKey: 's1:m1'), 'library:s1:m1');
      expect(
        currentNgRailEntryId(entries, tab: NavigationTabId.libraries, libraryKey: 's1:sections/42'),
        'library:s1:sections_42',
      );
      expect(currentNgRailEntryId(entries, tab: NavigationTabId.libraries, libraryKey: 's1:missing'), isNull);
      expect(currentNgRailEntryId(entries, tab: NavigationTabId.discover), 'tab:discover');
      expect(currentNgRailEntryId(entries, tab: NavigationTabId.search), 'tab:search');
      expect(currentNgRailEntryId(entries, tab: NavigationTabId.settings), 'tab:settings');
      expect(currentNgRailEntryId(entries, tab: NavigationTabId.liveTv), isNull);
      expect(currentNgRailEntryId(entries, tab: NavigationTabId.explore), isNull);
    });
  });
}
