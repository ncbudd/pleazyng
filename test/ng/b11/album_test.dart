import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/ng/tv/onboarding/ng_onb_page.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/ng/core/music/ng_music_model.dart';
import 'package:plezy/ng/tv/music/ng_album_page.dart';
import 'package:plezy/ng/tv/music/ng_album_source.dart' show ngAudioQualityLine;

import '../../test_helpers/media_items.dart';
import '../kit/kit_board.dart' show loadNgFonts;
import '../s3c/s3c_board.dart';

class FakeAlbumSource extends ChangeNotifier implements NgAlbumSource {
  FakeAlbumSource(this._data);

  NgAlbumData _data;
  int loads = 0;
  @override
  String? playingKey;
  @override
  bool isPlaying = true;
  @override
  NgAlbumDownloadState download = NgAlbumDownloadState.none;
  @override
  double? downloadFraction;

  @override
  NgAlbumData get data => _data;

  set data(NgAlbumData d) {
    _data = d;
    notifyListeners();
  }

  @override
  Future<void> load() async => loads++;
}

class FakeAlbumActions extends NgAlbumActions {
  final calls = <String>[];
  bool mix = true;
  bool pinnable = true;

  @override
  Future<void> play(BuildContext context, NgAlbumData data, {bool shuffle = false}) async =>
      calls.add(shuffle ? 'shuffle' : 'play');

  @override
  Future<void> playTrack(BuildContext context, NgAlbumData data, MediaItem track) async =>
      calls.add('track:${track.title}');

  @override
  Future<void> download(BuildContext context, MediaItem album) async => calls.add('download');

  @override
  bool canInstantMix(BuildContext context, MediaItem album) => mix;

  @override
  Future<void> instantMix(BuildContext context, MediaItem album) async => calls.add('mix');

  @override
  Future<void> discovery(BuildContext context, MediaItem album) async => calls.add('discovery');

  @override
  bool canPin(BuildContext context, MediaItem album) => pinnable;

  @override
  Future<void> pin(BuildContext context, MediaItem album) async => calls.add('pin');

  @override
  Future<void> Function()? openArtist(BuildContext context, MediaItem album) =>
      () async => calls.add('artist');

  @override
  void openClassic(BuildContext context, MediaItem album, {required bool offline}) => calls.add('classic');

  @override
  void showMenu(BuildContext focusContext) => calls.add('menu');
}

MediaItem track(int n, String title, int ms, {String? artist}) => testMediaItem(
  id: 't$n',
  kind: MediaKind.track,
  title: title,
  index: n,
  durationMs: ms,
  parentTitle: 'Life Is People',
  grandparentTitle: 'Example Artist',
  originalTitle: artist,
  serverId: 's1',
);

NgAlbumData data() => NgAlbumData(
  album: testMediaItem(
    id: 'a1',
    kind: MediaKind.album,
    title: 'Life Is People',
    parentTitle: 'Example Artist',
    year: 2012,
    thumbPath: 'art:kit-arrival-2016-poster.jpg',
    serverId: 's1',
  ),
  format: 'FLAC 44.1 kHz · 16 bit',
  tracks: [
    track(1, 'There Is a Valley', 180000),
    track(2, 'Big Painter', 257000),
    track(3, 'The Never Ending Happening', 334000),
    track(4, 'This World', 231000),
    track(5, 'The Healing Day', 248000),
    track(6, 'City of Dreams', 325000),
    track(7, 'Be at Peace with Yourself', 222000),
    track(8, 'Empires', 299000, artist: 'Guest Singer'),
    track(9, 'Cosmic Concerto', 316000),
  ],
);

Future<void> pump(WidgetTester tester, FakeAlbumSource source, FakeAlbumActions actions, {bool golden = false}) async {
  await BoardArt.prepare(tester, ['art:kit-arrival-2016-poster.jpg']);
  await pumpCanvas(
    tester,
    NgAlbumPage(source: source, actions: actions),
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

  test('the quality line is rate and depth when the stream reports them, the bitrate only as a fallback', () {
    expect(
      ngAudioQualityLine(container: 'flac', sampleRate: '44.1 kHz', bitDepth: '16 bit', bitrate: 1411),
      'FLAC 44.1 kHz · 16 bit',
    );
    expect(ngAudioQualityLine(container: 'flac', sampleRate: '96 kHz', bitrate: 2300), 'FLAC 96 kHz');
    expect(ngAudioQualityLine(container: 'flac', bitrate: 1411), 'FLAC · 1411 kbps');
    expect(ngAudioQualityLine(container: 'mp3'), 'MP3');
    expect(ngAudioQualityLine(), isNull);
  });

  testWidgets('album shows the cover facts, the buttons and the tracks with the playing one marked', (tester) async {
    final source = FakeAlbumSource(data())..playingKey = track(7, 'x', 1).globalKey;
    await pump(tester, source, FakeAlbumActions(), golden: true);
    expect(source.loads, 1);
    expect(find.text('Life Is People'), findsOneWidget);
    expect(find.textContaining('Example Artist  ·  2012  ·  9 tracks'), findsOneWidget);
    expect(find.text('FLAC 44.1 kHz · 16 bit'), findsOneWidget);
    expect(find.text('Play'), findsOneWidget);
    expect(find.text('Shuffle'), findsOneWidget);
    expect(find.text('Download'), findsOneWidget);
    expect(find.text('More'), findsOneWidget);
    expect(find.text('Be at Peace with Yourself'), findsOneWidget);
    expect(find.text('Playing'), findsOneWidget);
    expect(find.text('3:00'), findsOneWidget);
    expect(find.text('Guest Singer'), findsOneWidget);
    await expectCanvas('mus-05-album-1200');
  });

  testWidgets('Play, Shuffle, Download and a track run the actions', (tester) async {
    final actions = FakeAlbumActions();
    await pump(tester, FakeAlbumSource(data()), actions);
    await tester.tap(find.text('Play'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Shuffle'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Download'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Big Painter'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(actions.calls, ['play', 'shuffle', 'download', 'track:Big Painter']);
  });

  testWidgets('focus starts on Play; Right reaches Shuffle; OK plays', (tester) async {
    final actions = FakeAlbumActions();
    await pump(tester, FakeAlbumSource(data()), actions);
    await key(tester, LogicalKeyboardKey.arrowRight);
    await key(tester, LogicalKeyboardKey.select);
    expect(actions.calls, ['shuffle']);
  });

  testWidgets('More offers Instant Mix, discovery, pin, go to artist, the menu and the classic view', (tester) async {
    final actions = FakeAlbumActions();
    await pump(tester, FakeAlbumSource(data()), actions);
    await tester.tap(find.text('More'));
    await tester.pump(const Duration(milliseconds: 400));
    for (final label in [
      'Instant Mix',
      'Music discovery',
      'Pin to Music Home',
      'Go to artist',
      'All album actions',
      'Classic album view',
    ]) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    await tester.tap(find.text('Instant Mix'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('More'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Classic album view'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(actions.calls, ['mix', 'classic']);
  });

  testWidgets('More leaves out what the server cannot do', (tester) async {
    final actions = FakeAlbumActions()
      ..mix = false
      ..pinnable = false;
    await pump(tester, FakeAlbumSource(data()), actions);
    await tester.tap(find.text('More'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Instant Mix'), findsNothing);
    expect(find.text('Pin to Music Home'), findsNothing);
  });

  testWidgets('the download pill follows the download state', (tester) async {
    final source = FakeAlbumSource(data())..download = NgAlbumDownloadState.downloading;
    source.downloadFraction = .4;
    await pump(tester, source, FakeAlbumActions());
    expect(find.text('Downloading 40%'), findsOneWidget);
    source.download = NgAlbumDownloadState.done;
    source.data = data();
    await tester.pump();
    expect(find.text('Downloaded'), findsOneWidget);
    source.download = NgAlbumDownloadState.hidden;
    source.data = data();
    await tester.pump();
    expect(find.text('Downloaded'), findsNothing);
  });

  testWidgets('loading, failed and empty say so', (tester) async {
    final source = FakeAlbumSource(NgAlbumData(album: data().album, loading: true));
    await pump(tester, source, FakeAlbumActions());
    expect(find.text('Loading the tracks'), findsOneWidget);
    source.data = NgAlbumData(album: data().album, failed: true);
    await tester.pump();
    expect(find.text('The tracks could not be loaded'), findsOneWidget);
    source.data = NgAlbumData(album: data().album);
    await tester.pump();
    expect(find.text('This album has no tracks'), findsOneWidget);
  });
}
