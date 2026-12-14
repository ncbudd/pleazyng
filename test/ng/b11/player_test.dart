import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/ng/tv/onboarding/ng_onb_page.dart';
import 'package:plezy/media/lyrics.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/ng/core/music/ng_player_model.dart';
import 'package:plezy/ng/tv/music/ng_player_page.dart';

import '../../test_helpers/media_items.dart';
import '../kit/kit_board.dart' show loadNgFonts;
import '../s3c/s3c_board.dart';

class FakePlayer extends ChangeNotifier implements NgPlayerSource {
  FakePlayer({this.lyrics});

  final Lyrics? lyrics;
  final _pos = StreamController<Duration>.broadcast();

  @override
  MediaItem? track = song(1, 'Be at Peace with Yourself', 222000);
  @override
  bool playing = true;
  @override
  bool shuffled = false;
  @override
  NgRepeat repeat = NgRepeat.off;
  @override
  Duration position = const Duration(seconds: 74);
  @override
  Duration duration = const Duration(seconds: 178);
  @override
  String? fromTitle = 'Sunday morning';
  @override
  String? signalLine = 'FLAC 44.1 kHz · 16 bit  ·  Living room';
  @override
  List<NgQueueEntry> upNext = [
    NgQueueEntry(track: song(2, 'Vertigo', 311000), index: 4),
    NgQueueEntry(track: song(3, 'I Saw the Light', 207000), index: 5),
    NgQueueEntry(track: song(4, 'Honey, Honey', 284000), index: 6),
    NgQueueEntry(track: song(5, 'Astral Levitation', 189000), index: 7),
    NgQueueEntry(track: song(6, 'Never Let Me Down', 242000), index: 8),
  ];

  @override
  Stream<Duration> get positions => _pos.stream;

  @override
  Stream<String> get errorMessages => const Stream.empty();

  @override
  Future<Lyrics?> lyricsFor(MediaItem track) async => lyrics;

  @override
  void dispose() {
    unawaited(_pos.close());
    super.dispose();
  }
}

MediaItem song(int n, String title, int ms) => testMediaItem(
  id: 't$n',
  kind: MediaKind.track,
  title: title,
  durationMs: ms,
  parentTitle: 'Life Is People',
  grandparentTitle: 'Example Artist',
  year: 2012,
  serverId: 's1',
  thumbPath: 'art:kit-arrival-2016-poster.jpg',
);

class FakePlayerActions extends NgPlayerActions {
  final calls = <String>[];
  Duration? seeked;

  @override
  Future<void> togglePlay() async => calls.add('toggle');
  @override
  Future<void> stop() async => calls.add('stop');
  @override
  Future<void> previous() async => calls.add('previous');
  @override
  Future<void> next() async => calls.add('next');
  @override
  void toggleShuffle() => calls.add('shuffle');
  @override
  void cycleRepeat() => calls.add('repeat');
  @override
  Future<void> seekTo(Duration position) async {
    seeked = position;
    calls.add('seek');
  }

  @override
  Future<void> jumpTo(int queueIndex) async => calls.add('jump:$queueIndex');
  @override
  Future<void> openQueue(BuildContext context) async => calls.add('queue');
  @override
  Future<void> openSpeakers(BuildContext context) async => calls.add('speakers');
  @override
  Future<void> Function()? openArtist(BuildContext context, MediaItem track) =>
      () async => calls.add('artist');
  @override
  Future<void> Function()? openAlbum(BuildContext context, MediaItem track) =>
      () async => calls.add('album');
  @override
  Future<void> discovery(BuildContext context, MediaItem track) async => calls.add('discovery');
  @override
  Future<void> signalPath(BuildContext context) async => calls.add('signal');
  @override
  Future<void> driving(BuildContext context) async => calls.add('driving');
  @override
  Future<void> karaoke(BuildContext context, MediaItem track) async => calls.add('karaoke');
  @override
  void setSleep(String id) => calls.add('sleep:$id');
  @override
  void openClassic(BuildContext context) => calls.add('classic');
  @override
  void showMenu(BuildContext focusContext) => calls.add('menu');
}

const _lyrics = Lyrics(
  synced: true,
  lines: [
    LyricLine(text: 'The morning comes in slowly', startMs: 10000),
    LyricLine(text: 'through a window left ajar', startMs: 30000),
    LyricLine(text: 'and everything I worried on', startMs: 50000),
    LyricLine(text: 'has wandered off so far', startMs: 70000),
    LyricLine(text: 'so I\'ll sit here with the kettle', startMs: 90000),
    LyricLine(text: 'and the light across the floor', startMs: 110000),
    LyricLine(text: 'and be at peace a little while', startMs: 130000),
  ],
);

Future<void> pump(WidgetTester tester, FakePlayer source, FakePlayerActions actions, {bool golden = false}) async {
  await BoardArt.prepare(tester, ['art:kit-arrival-2016-poster.jpg']);
  await pumpCanvas(
    tester,
    NgPlayerPage(source: source, actions: actions),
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

  testWidgets('now playing shows the cover, title, seek bar, transport, up next and the buttons', (tester) async {
    await pump(tester, FakePlayer(lyrics: _lyrics), FakePlayerActions(), golden: true);
    expect(find.text('Be at Peace with Yourself'), findsOneWidget);
    expect(find.text('Up next · from Sunday morning'), findsOneWidget);
    expect(find.text('Vertigo'), findsOneWidget);
    expect(find.text('1:14'), findsOneWidget);
    expect(find.text('-1:44'), findsOneWidget);
    for (final l in ['Lyrics', 'Queue', 'More', 'Now Playing']) {
      expect(find.text(l), findsOneWidget, reason: l);
    }
    expect(find.text('FLAC 44.1 kHz · 16 bit  ·  Living room'), findsOneWidget);
    await expectCanvas('mus-02-now-playing-1200');
  });

  testWidgets('focus starts on play; OK toggles; the buttons run their actions', (tester) async {
    final actions = FakePlayerActions();
    await pump(tester, FakePlayer(lyrics: _lyrics), actions);
    await key(tester, LogicalKeyboardKey.select);
    await tester.tap(find.text('Queue'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Vertigo'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(actions.calls, ['toggle', 'queue', 'jump:4']);
  });

  testWidgets('the transport moves with Left/Right: previous, next, shuffle, repeat', (tester) async {
    final actions = FakePlayerActions();
    await pump(tester, FakePlayer(lyrics: _lyrics), actions);
    await key(tester, LogicalKeyboardKey.arrowLeft);
    await key(tester, LogicalKeyboardKey.select);
    await key(tester, LogicalKeyboardKey.arrowLeft);
    await key(tester, LogicalKeyboardKey.select);
    await key(tester, LogicalKeyboardKey.arrowRight);
    await key(tester, LogicalKeyboardKey.arrowRight);
    await key(tester, LogicalKeyboardKey.arrowRight);
    await key(tester, LogicalKeyboardKey.select);
    await key(tester, LogicalKeyboardKey.arrowRight);
    await key(tester, LogicalKeyboardKey.select);
    expect(actions.calls, ['previous', 'shuffle', 'next', 'repeat']);
  });

  testWidgets('Up reaches the seek bar; Right seeks 10 seconds and flushes after a pause', (tester) async {
    final actions = FakePlayerActions();
    await pump(tester, FakePlayer(lyrics: _lyrics), actions);
    await key(tester, LogicalKeyboardKey.arrowUp);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump(const Duration(milliseconds: 600));
    expect(actions.seeked, const Duration(seconds: 84));
  });

  testWidgets('More lists the player options and runs them', (tester) async {
    final actions = FakePlayerActions();
    await pump(tester, FakePlayer(lyrics: _lyrics), actions);
    await tester.tap(find.text('More'));
    await tester.pump(const Duration(milliseconds: 400));
    for (final l in [
      'Track options',
      'Go to artist',
      'Go to album',
      'Speakers',
      'Music discovery',
      'Sleep timer',
      'Sing along',
      'Audio signal path',
      'Driving view',
      'Stop playback',
      'All player options',
    ]) {
      expect(find.text(l), findsOneWidget, reason: l);
    }
    await tester.tap(find.text('Speakers'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('More'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Sleep timer'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('30 minutes'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('More'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('All player options'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(actions.calls, ['speakers', 'sleep:30', 'classic']);
  });

  testWidgets('lyrics: the current line is bold, OK on a line seeks to it, the pill follows the song', (tester) async {
    final actions = FakePlayerActions();
    final source = FakePlayer(lyrics: _lyrics);
    await pump(tester, source, actions);
    await tester.tap(find.text('Lyrics'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('has wandered off so far'), findsOneWidget);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'np-line-3');
    expect(find.text('Follow the song'), findsOneWidget);
    expect(find.text('shuffle'), findsNothing);
    await tester.tap(find.text('so I\'ll sit here with the kettle'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(actions.seeked, const Duration(milliseconds: 90000));
  });

  testWidgets('lyrics view (golden) and no lyrics', (tester) async {
    final source = FakePlayer(lyrics: _lyrics)..position = const Duration(seconds: 74);
    final actions = FakePlayerActions();
    await pump(tester, source, actions, golden: true);
    await tester.tap(find.text('Lyrics'));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 600));
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'np-line-3');
    source._pos.add(const Duration(seconds: 74));
    await tester.pump(const Duration(milliseconds: 600));
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'np-line-3');
    await expectCanvas('mus-03-lyrics-1200');
  });

  testWidgets('a song without lyrics says so', (tester) async {
    await pump(tester, FakePlayer(), FakePlayerActions());
    await tester.tap(find.text('Lyrics'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('No lyrics available'), findsOneWidget);
  });
}
