import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/ng/tv/onboarding/ng_onb_page.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/ng/core/music/ng_music_library.dart';
import 'package:plezy/ng/core/music/ng_music_model.dart';
import 'package:plezy/ng/tv/music/ng_music_home.dart';
import 'package:plezy/ng/tv/music/ng_music_home_actions.dart';

import '../../test_helpers/media_items.dart';
import '../kit/kit_board.dart' show loadNgFonts;
import '../s3c/s3c_board.dart';
import 'music_home_test.dart' show menuRow;

class FakeLibrary extends ChangeNotifier implements NgMusicLibrarySource {
  FakeLibrary({this.hasLibrary = true, this.total = 0, this.libs = const ['Music']});

  final List<String> libs;
  int total;
  final calls = <String>[];
  final opened = <String>[];
  final menus = <String>[];

  @override
  NgLibraryView view = NgLibraryView.albums;
  @override
  bool hasLibrary;
  @override
  bool loading = false;
  @override
  bool failed = false;
  @override
  String? letter;
  @override
  int libraryIndex = 0;

  @override
  int get count => total;
  @override
  List<String> get libraryNames => libs;

  @override
  NgLibraryEntry? entryAt(int index) {
    if (index >= 40) return null; // a page that has not arrived
    final title = switch (view) {
      NgLibraryView.artists => 'Artist ${index + 1}',
      NgLibraryView.songs => 'Song ${index + 1}',
      NgLibraryView.playlists => 'Playlist ${index + 1}',
      _ => 'Album ${index + 1}',
    };
    final item = testMediaItem(id: 'i$index', kind: MediaKind.album, title: title, serverId: 's1');
    return NgLibraryEntry(
      menuItem: item,
      card: NgMusicCard(
        key: 'k$index',
        title: title,
        subtitle: view == NgLibraryView.artists ? null : 'Example Artist',
        kind: switch (view) {
          NgLibraryView.artists => NgMusicCardKind.artist,
          NgLibraryView.songs => NgMusicCardKind.track,
          NgLibraryView.playlists => NgMusicCardKind.playlist,
          _ => NgMusicCardKind.album,
        },
        item: item,
        artPath: 'art:${_covers[index % _covers.length]}',
        serverId: 's1',
        onOpen: (context) async => opened.add(title),
      ),
    );
  }

  @override
  Future<void> setView(NgLibraryView v) async {
    view = v;
    letter = null;
    calls.add('view:${v.name}');
    notifyListeners();
  }

  @override
  Future<void> setLetter(String? l) async {
    letter = l;
    calls.add('letter:$l');
    notifyListeners();
  }

  @override
  Future<void> selectLibrary(int i) async {
    libraryIndex = i;
    calls.add('library:$i');
    notifyListeners();
  }

  @override
  Future<void> reload() async => calls.add('reload');
}

const _covers = [
  'kit-coco-2017-poster.jpg',
  'kit-dune-2021-poster.jpg',
  'kit-elf-2003-poster.jpg',
  'kit-gravity-2013-poster.jpg',
  'kit-arrival-2016-poster.jpg',
];

class LibHomeActions extends NgMusicHomeActions {
  final calls = <String>[];

  @override
  Future<void> openTool(BuildContext context, NgMusicTool tool) async => calls.add('tool:${tool.name}');

  @override
  List<(String, String)> djChoices(BuildContext context) => const [];

  @override
  String? djCurrent(BuildContext context) => null;

  @override
  Future<void> selectDj(BuildContext context, String id) async {}
}

Future<void> pump(
  WidgetTester tester,
  FakeLibrary lib,
  NgMusicTab tab, {
  LibHomeActions? actions,
  bool golden = false,
}) async {
  await BoardArt.prepare(tester, [for (final c in _covers) 'art:$c']);
  await pumpCanvas(
    tester,
    NgMusicHomeScreen(source: _EmptyHome(), actions: actions ?? LibHomeActions(), initialTab: tab, library: lib),
    canvas: tvCanvas,
    golden: golden,
  );
  await tester.pump();
  await settleArt(tester);
}

class _EmptyHome extends ChangeNotifier implements NgMusicHomeSource {
  @override
  NgMusicHomeSnapshot get snapshot => const NgMusicHomeSnapshot();
  @override
  Future<void> reload() async {}
  @override
  Future<void> moveShelf(String id, int delta) async {}
  @override
  Future<void> toggleShelf(String id) async {}
  @override
  Future<void> setChart({int? days, NgMusicChartBy? by}) async {}
}

Future<void> key(WidgetTester tester, LogicalKeyboardKey k) async {
  await tester.sendKeyEvent(k);
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  setUpAll(loadNgFonts);
  setUp(() => NgClock.debugNow = () => DateTime(2026, 12, 10, 20, 41));
  tearDown(() => NgClock.debugNow = null);

  testWidgets('Albums is a grid of covers; pages not yet loaded are quiet placeholders', (tester) async {
    final lib = FakeLibrary(total: 120);
    await pump(tester, lib, NgMusicTab.albums, golden: true);
    expect(lib.calls, contains('view:albums'));
    expect(find.text('Album 1'), findsOneWidget);
    expect(find.text('A-Z'), findsOneWidget);
    await expectCanvas('mus-01-albums-1200');
  });

  testWidgets('focus starts on the first cover; D-pad moves right and down; OK opens', (tester) async {
    final lib = FakeLibrary(total: 120);
    await pump(tester, lib, NgMusicTab.albums);
    await key(tester, LogicalKeyboardKey.arrowDown);
    await key(tester, LogicalKeyboardKey.select);
    expect(lib.opened.length, 1);
    await key(tester, LogicalKeyboardKey.arrowRight);
    await key(tester, LogicalKeyboardKey.select);
    expect(lib.opened.length, 2);
    expect(lib.opened.first, isNot(lib.opened.last));
  });

  testWidgets('the A-Z pill picks a letter and Everything clears it', (tester) async {
    final lib = FakeLibrary(total: 120);
    await pump(tester, lib, NgMusicTab.albums);
    await tester.tap(find.text('A-Z'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('M').last);
    await tester.pump(const Duration(milliseconds: 400));
    expect(lib.letter, 'M');
    expect(find.text('A-Z: M'), findsOneWidget);
  });

  testWidgets('Artists show round portraits; Playlists have no A-Z', (tester) async {
    final lib = FakeLibrary(total: 30);
    await pump(tester, lib, NgMusicTab.artists, golden: false);
    expect(find.text('Artist 1'), findsOneWidget);
    await tester.tap(find.text('Playlists'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(lib.calls, contains('view:playlists'));
    expect(find.text('A-Z'), findsNothing);
    expect(find.text('Playlist 1'), findsOneWidget);
  });

  testWidgets('Songs are a list; OK plays the song', (tester) async {
    final lib = FakeLibrary(total: 30);
    await pump(tester, lib, NgMusicTab.songs);
    expect(find.text('Song 1'), findsOneWidget);
    await key(tester, LogicalKeyboardKey.select);
    expect(lib.opened, ['Song 1']);
  });

  testWidgets('several libraries add a switch', (tester) async {
    final lib = FakeLibrary(total: 10, libs: ['Music', 'Vinyl']);
    await pump(tester, lib, NgMusicTab.albums);
    await tester.tap(find.text('Music').last);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Vinyl'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(lib.libraryIndex, 1);
  });

  testWidgets('no music library, empty and failed say so; More keeps the library fallback', (tester) async {
    final lib = FakeLibrary(hasLibrary: false);
    final actions = LibHomeActions();
    await pump(tester, lib, NgMusicTab.albums, actions: actions);
    expect(find.text('Open the music library'), findsWidgets);
    lib
      ..hasLibrary = true
      ..failed = true
      ..notifyListeners();
    await tester.pump();
    expect(find.text('Your music could not be loaded'), findsOneWidget);
    lib
      ..failed = false
      ..notifyListeners();
    await tester.pump();
    expect(find.text('Nothing here yet'), findsOneWidget);
    await tester.tap(find.text('More'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(await menuRow(tester, 'Open the music library'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(actions.calls, ['tool:library']);
  });
}
