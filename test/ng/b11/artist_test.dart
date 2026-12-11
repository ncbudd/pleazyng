import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/ng/tv/onboarding/ng_onb_page.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/ng/core/music/ng_music_model.dart';
import 'package:plezy/ng/tv/music/ng_artist_page.dart';

import '../../test_helpers/media_items.dart';
import '../kit/kit_board.dart' show loadNgFonts;
import '../s3c/s3c_board.dart';

class FakeArtistSource extends ChangeNotifier implements NgArtistSource {
  FakeArtistSource(this._data);

  NgArtistData _data;
  int loads = 0;

  @override
  NgArtistData get data => _data;

  set data(NgArtistData d) {
    _data = d;
    notifyListeners();
  }

  @override
  Future<void> load() async => loads++;
}

class FakeArtistActions extends NgArtistActions {
  final calls = <String>[];
  bool mix = true;

  @override
  Future<void> play(BuildContext context, MediaItem artist, {bool shuffle = false}) async =>
      calls.add(shuffle ? 'shuffle' : 'play');

  @override
  bool canInstantMix(BuildContext context, MediaItem artist) => mix;

  @override
  Future<void> instantMix(BuildContext context, MediaItem artist) async => calls.add('mix');

  @override
  Future<void> discovery(BuildContext context, MediaItem artist) async => calls.add('discovery');

  @override
  bool canPin(BuildContext context, MediaItem artist) => true;

  @override
  Future<void> pin(BuildContext context, MediaItem artist) async => calls.add('pin');

  @override
  Future<void> openAlbum(BuildContext context, MediaItem album) async => calls.add('album:${album.title}');

  @override
  void openClassic(BuildContext context, MediaItem artist) => calls.add('classic');

  @override
  void showMenu(BuildContext focusContext) => calls.add('menu');
}

const _covers = ['kit-coco-2017-poster.jpg', 'kit-dune-2021-poster.jpg', 'kit-elf-2003-poster.jpg'];

MediaItem album(int i, String title, int year) => testMediaItem(
  id: 'a$i',
  kind: MediaKind.album,
  title: title,
  year: year,
  thumbPath: 'art:${_covers[i % _covers.length]}',
  serverId: 's1',
);

NgArtistData data() => NgArtistData(
  artist: testMediaItem(
    id: 'ar1',
    kind: MediaKind.artist,
    title: 'Example Artist',
    summary: 'A made-up artist for tests, known for slow records and long songs about trains and weather.',
    genres: ['Folk', 'Ambient'],
    thumbPath: 'art:kit-arrival-2016-poster.jpg',
    serverId: 's1',
  ),
  groups: [
    NgArtistGroup(
      id: 'albums',
      title: 'Albums',
      albums: [album(0, 'Sky Songs', 2019), album(1, 'Paper Moon', 2015), album(2, 'Quiet Rooms', 2011)],
    ),
    NgArtistGroup(id: 'live', title: 'Live', albums: [album(1, 'Live at the Barn', 2020)]),
  ],
);

Future<void> pump(
  WidgetTester tester,
  FakeArtistSource source,
  FakeArtistActions actions, {
  bool golden = false,
}) async {
  await BoardArt.prepare(tester, ['art:kit-arrival-2016-poster.jpg', ..._covers.map((c) => 'art:$c')]);
  await pumpCanvas(
    tester,
    NgArtistPage(source: source, actions: actions),
    canvas: tvCanvas,
    golden: golden,
  );
  await tester.pump();
  await settleArt(tester);
}

Future<void> key(WidgetTester tester, LogicalKeyboardKey k) async {
  await tester.sendKeyEvent(k);
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  setUpAll(loadNgFonts);
  setUp(() => NgClock.debugNow = () => DateTime(2026, 12, 10, 20, 41));
  tearDown(() => NgClock.debugNow = null);

  testWidgets('artist shows the portrait, facts, buttons and the discography rows', (tester) async {
    final source = FakeArtistSource(data());
    await pump(tester, source, FakeArtistActions(), golden: true);
    expect(source.loads, 1);
    expect(find.text('Example Artist'), findsOneWidget);
    expect(find.text('Folk, Ambient  ·  4 albums'), findsOneWidget);
    for (final l in ['Play', 'Shuffle', 'Artist radio', 'More', 'Albums', 'Live', 'Sky Songs', 'Live at the Barn']) {
      expect(find.text(l), findsOneWidget, reason: l);
    }
    await expectCanvas('mus-04-artist-1200');
  });

  testWidgets('Play, Shuffle and Artist radio run the actions', (tester) async {
    final actions = FakeArtistActions();
    await pump(tester, FakeArtistSource(data()), actions);
    await tester.tap(find.text('Play'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Shuffle'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Artist radio'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(actions.calls, ['play', 'shuffle', 'mix']);
  });

  testWidgets('Artist radio is left out when the server has no instant mix', (tester) async {
    await pump(tester, FakeArtistSource(data()), FakeArtistActions()..mix = false);
    expect(find.text('Artist radio'), findsNothing);
  });

  testWidgets('focus starts on Play; Down reaches the first album; OK opens it', (tester) async {
    final actions = FakeArtistActions();
    await pump(tester, FakeArtistSource(data()), actions);
    await key(tester, LogicalKeyboardKey.arrowDown);
    await key(tester, LogicalKeyboardKey.select);
    expect(actions.calls.single, startsWith('album:'));
  });

  testWidgets('More offers radio, discovery, pin, the menu and the classic view', (tester) async {
    final actions = FakeArtistActions();
    await pump(tester, FakeArtistSource(data()), actions);
    await tester.tap(find.text('More'));
    await tester.pump(const Duration(milliseconds: 400));
    for (final l in [
      'Instant Mix',
      'Music discovery',
      'Pin to Music Home',
      'All artist actions',
      'Classic artist view',
    ]) {
      expect(find.text(l), findsOneWidget, reason: l);
    }
    await tester.tap(find.text('Classic artist view'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(actions.calls, ['classic']);
  });

  testWidgets('loading, failed and empty say so', (tester) async {
    final a = data().artist;
    final source = FakeArtistSource(NgArtistData(artist: a, loading: true));
    await pump(tester, source, FakeArtistActions());
    expect(find.text('Loading the albums'), findsOneWidget);
    source.data = NgArtistData(artist: a, failed: true);
    await tester.pump();
    expect(find.text('The albums could not be loaded'), findsOneWidget);
    source.data = NgArtistData(artist: a);
    await tester.pump();
    expect(find.text('No albums for this artist'), findsOneWidget);
  });
}
