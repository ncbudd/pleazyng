import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:plezy/ng/tv/parts/ng_art.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/media_playlist.dart';
import 'package:plezy/ng/core/detail/ng_list_controller.dart';
import 'package:plezy/ng/tv/detail/ng_list_page.dart';
import 'package:plezy/ng/tv/home/ng_home_cards.dart' show NgQualityBadges;
import 'package:plezy/ng/tv/onboarding/ng_onb_page.dart';

import '../kit/kit_board.dart' show loadNgFonts;
import '../../test_helpers/media_items.dart';
import 'detail_fixtures.dart' show boardMovie, boardVersion;
import 's3c_board.dart';

const _posters = [
  'art:kit-coco-2017-poster.jpg',
  'art:kit-coraline-2009-poster.jpg',
  'art:kit-dune-2021-poster.jpg',
  'art:kit-elf-2003-poster.jpg',
];
const _backdrop = 'art:kit-avatar-2009-backdrop.jpg';

MediaItem _film(int i, {bool watched = false}) => testMediaItem(
  id: 'f$i',
  title: ['Coco', 'Coraline', 'Dune', 'Elf'][i % 4],
  year: 2003 + i * 4,
  thumbPath: _posters[i % 4],
  durationMs: (90 + i) * 60000,
  viewCount: watched ? 1 : null,
  artPath: _backdrop,
  serverId: 's1',
);

MediaItem _collection({String? art = _backdrop, String? summary = 'Four films the house keeps coming back to.'}) =>
    testMediaItem(
      id: 'c1',
      kind: MediaKind.collection,
      title: 'Family favourites',
      summary: summary,
      thumbPath: _posters[0],
      artPath: art,
      serverId: 's1',
    );

MediaPlaylist _playlist() => const MediaPlaylist(
  id: 'p1',
  backend: MediaBackend.plex,
  title: 'Friday night',
  playlistType: 'video',
  leafCount: 4,
  durationMs: 6 * 60 * 60000,
  serverId: 's1',
);

class _Source implements NgListSource {
  _Source(this.list, {this.fail = false});

  final List<MediaItem> list;
  final bool fail;
  final List<String> calls = [];

  @override
  Future<List<MediaItem>> items(NgListSubject subject) async {
    if (fail) throw StateError('no server');
    return list;
  }

  @override
  Future<void> play(NgListSubject subject, {required bool shuffle, MediaItem? start}) async =>
      calls.add('play ${shuffle ? 'shuffle' : 'order'} ${start?.id ?? ''}'.trimRight());
}

class _Actions implements NgListActions {
  final List<String> calls = [];
  bool classicChanged = false;

  @override
  void openItem(BuildContext context, MediaItem item) => calls.add('open ${item.id}');

  @override
  Future<bool> openClassic(BuildContext context, NgListSubject subject) async {
    calls.add('classic');
    return classicChanged;
  }

  @override
  Widget decorate(BuildContext context, MediaItem item, Widget child) => child;

  @override
  void showMenu(BuildContext focusContext) => calls.add('menu');
}

Future<_Source> _pump(
  WidgetTester tester,
  NgListSubject subject, {
  required _Actions actions,
  Size canvas = boardCanvas,
  bool golden = false,
  _Source? source,
}) async {
  NgClock.debugNow = () => DateTime(2026, 12, 10, 20, 59);
  addTearDown(() => NgClock.debugNow = null);
  final src = source ?? _Source([_film(0, watched: true), _film(1, watched: true), _film(2), _film(3)]);
  await BoardArt.prepare(tester, [..._posters, _backdrop], frosts: [_backdrop]);
  await pumpCanvas(
    tester,
    NgListPage(key: UniqueKey(), subject: subject, source: src, actions: actions),
    canvas: canvas,
    golden: golden,
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  await settleArt(tester);
  await tester.pump();
  return src;
}

void main() {
  setUpAll(() async {
    LocaleSettings.setLocaleSync(AppLocale.en);
    await loadNgFonts();
  });

  group('collection and playlist goldens (det-04, det-05)', () {
    testWidgets('collection', (tester) async {
      await _pump(tester, NgListSubject.collection(_collection()), actions: _Actions(), golden: true);
      await expectCanvas('s3c-list-collection');
    });

    testWidgets('collection-1200', (tester) async {
      await _pump(tester, NgListSubject.collection(_collection()), actions: _Actions(), canvas: tvCanvas, golden: true);
      await expectCanvas('s3c-list-collection-1200');
    });

    testWidgets('collection without art of its own, 1200', (tester) async {
      await _pump(
        tester,
        NgListSubject.collection(_collection(art: null)),
        actions: _Actions(),
        canvas: tvCanvas,
        golden: true,
      );
      await expectCanvas('s3c-list-collection-fallback-1200');
    });

    testWidgets('playlist', (tester) async {
      await _pump(tester, NgListSubject.playlist(_playlist()), actions: _Actions(), golden: true);
      await expectCanvas('s3c-list-playlist');
    });

    testWidgets('playlist-1200', (tester) async {
      await _pump(tester, NgListSubject.playlist(_playlist()), actions: _Actions(), canvas: tvCanvas, golden: true);
      await expectCanvas('s3c-list-playlist-1200');
    });
  });

  group('collection page', () {
    testWidgets('shows the facts, and Play in order says where the first unwatched title is', (tester) async {
      await _pump(tester, NgListSubject.collection(_collection()), actions: _Actions());
      expect(find.text('Family favourites'), findsOneWidget);
      expect(find.text('Collection'), findsOneWidget);
      expect(find.text('4 titles'), findsOneWidget);
      expect(find.text('2 unwatched'), findsOneWidget);
      expect(find.text('Play in order'), findsOneWidget);
      expect(find.text('First unwatched: no. 3'), findsOneWidget);
    });

    testWidgets('posters carry a caption (title, year, Watched) and the quality badges', (tester) async {
      await _pump(tester, NgListSubject.collection(_collection()), actions: _Actions());
      expect(find.text('Coco'), findsOneWidget);
      expect(find.text('2003 · Watched'), findsOneWidget);
      expect(find.text('2007 · Watched'), findsOneWidget);
      expect(find.text('2011'), findsOneWidget);
      expect(find.byType(NgListPoster), findsNWidgets(4));
      expect(
        find.descendant(of: find.byType(NgListPoster), matching: find.byIcon(Symbols.check_rounded)),
        findsNWidgets(2),
      );
      final size = tester.getSize(find.byType(NgListPoster).first);
      expect(size.width, 110);
    });

    testWidgets('a 4K title shows its badge on the poster', (tester) async {
      final version = boardVersion(id: 'v', height: 2160, videoCodec: 'hevc', audioCodec: 'eac3', channels: 6);
      final film = boardMovie(id: 'k', title: 'Avatar', year: 2009, library: 'Movies', version: version);
      await _pump(
        tester,
        NgListSubject.collection(_collection()),
        actions: _Actions(),
        source: _Source([film, _film(1)]),
      );
      expect(find.byType(NgQualityBadges), findsOneWidget);
      expect(find.text('4K'), findsOneWidget);
    });

    testWidgets('Play in order never has a blank second line', (tester) async {
      final allWatched = _Source([_film(0, watched: true), _film(1, watched: true)]);
      await _pump(tester, NgListSubject.collection(_collection()), actions: _Actions(), source: allWatched);
      expect(find.text('Starts with no. 1'), findsOneWidget);
      final fresh = _Source([_film(0), _film(1)]);
      await _pump(tester, NgListSubject.collection(_collection()), actions: _Actions(), source: fresh);
      expect(find.text('Starts with no. 1'), findsOneWidget);
    });

    testWidgets('a collection with no art uses the first title\'s art, blurred; one with art does not', (tester) async {
      await _pump(tester, NgListSubject.collection(_collection(art: null)), actions: _Actions());
      expect(find.byType(NgSoftArt), findsWidgets);
      await _pump(tester, NgListSubject.collection(_collection()), actions: _Actions());
      expect(find.byType(NgSoftArt), findsNothing);
    });

    testWidgets('a collection with no summary pulls the action row up under the facts line (N2)', (tester) async {
      await _pump(tester, NgListSubject.collection(_collection()), actions: _Actions());
      final withSummary = tester.getTopLeft(find.byKey(const ValueKey('ng-list-play'))).dy;
      await _pump(tester, NgListSubject.collection(_collection(summary: null)), actions: _Actions());
      final without = tester.getTopLeft(find.byKey(const ValueKey('ng-list-play'))).dy;
      expect(withSummary - without, closeTo(84, 1)); // 42 dp at the 2x board scale
    });

    testWidgets('OK on Play in order plays the list; Right then OK shuffles it', (tester) async {
      final src = await _pump(tester, NgListSubject.collection(_collection()), actions: _Actions());
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump(const Duration(milliseconds: 200));
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pump();
      expect(src.calls, ['play order', 'play shuffle']);
    });

    testWidgets('More opens the side sheet; its row opens the full screen', (tester) async {
      final actions = _Actions();
      await _pump(tester, NgListSubject.collection(_collection()), actions: actions);
      await tester.tap(find.text('More'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Manage and download'), findsOneWidget);
      await tester.tap(find.text('Manage and download'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(actions.calls, contains('classic'));
    });

    testWidgets('a list that cannot load says so, and an empty one says it is empty', (tester) async {
      await _pump(
        tester,
        NgListSubject.collection(_collection()),
        actions: _Actions(),
        source: _Source(const [], fail: true),
      );
      expect(find.text('Could not load this list'), findsOneWidget);
      await _pump(tester, NgListSubject.collection(_collection()), actions: _Actions(), source: _Source(const []));
      expect(find.text('Nothing in here yet'), findsOneWidget);
    });
  });

  group('playlist page', () {
    testWidgets('lists the entries with the facts, and OK on an entry plays from there', (tester) async {
      final actions = _Actions();
      final src = await _pump(tester, NgListSubject.playlist(_playlist()), actions: actions);
      expect(find.text('Friday night'), findsOneWidget);
      expect(find.textContaining('Playlist'), findsWidgets);
      expect(find.text('Dune'), findsOneWidget);
      // Left column: Play, Shuffle, More; Right goes to the entries.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump(const Duration(milliseconds: 200));
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pump();
      expect(src.calls.single, startsWith('play order f'));
    });
  });
}
