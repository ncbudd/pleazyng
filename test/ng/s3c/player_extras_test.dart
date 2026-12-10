import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/ng/tv/player/ng_player_extras.dart';

import '../kit/kit_board.dart' show loadNgFonts;
import 'player_fixtures.dart';
import 's3c_board.dart';

const _canvases = [(boardCanvas, ''), (tvCanvas, '-1200')];

/// The lines of ply-03.
const _stats = NgPlaybackStats(
  lines: [
    ('Video', 'HEVC 10-bit · 3840 × 2160 · 24 fps'),
    ('Colour', 'HDR10 · BT.2020 · no tone mapping'),
    ('Audio', 'TrueHD Atmos 7.1 · sent untouched'),
    ('Speed', '58.2 Mbps now · 41.0 average'),
    ('Buffer', '38 s ahead'),
    ('Dropped frames', '0 of 104,212'),
    ('Decoder', 'Hardware (c2.nvidia.hevc)'),
    ('From', 'Tower · direct play · on this network'),
  ],
);

const _streams = [
  NgStreamOption(
    id: 's1',
    title: '4K · Dolby Vision',
    sound: 'Dolby Atmos 7.1',
    size: '48 GB',
    source: 'Real-Debrid',
  ),
  NgStreamOption(id: 's2', title: '4K · HDR10', sound: 'TrueHD 7.1', size: '41.7 GB', source: 'Real-Debrid'),
  NgStreamOption(id: 's3', title: '1080p · Remux', sound: 'DTS-HD MA 5.1', size: '28.4 GB', source: 'Real-Debrid'),
  NgStreamOption(id: 's4', title: '1080p · WEB-DL', sound: 'Dolby Digital+ 5.1', size: '9.8 GB', source: 'TorBox'),
  NgStreamOption(
    id: 's5',
    title: '1080p · x264',
    sound: 'Dolby Digital 5.1',
    size: '3.1 GB',
    source: 'Cinema catalogue',
  ),
  NgStreamOption(id: 's6', title: '720p', sound: 'AAC stereo', size: '1.4 GB', source: 'Cinema catalogue'),
  NgStreamOption(
    id: 's7',
    title: '4K · HDR10+',
    sound: 'DTS-HD MA 5.1',
    size: '22.4 GB',
    source: 'TorBox',
    ready: false,
  ),
  NgStreamOption(
    id: 's8',
    title: '1080p · 3D',
    sound: 'Dolby Digital 5.1',
    size: '16.2 GB',
    source: 'TorBox',
    stereo3d: true,
  ),
];

const Widget _plain = ColoredBox(color: Color(0xFF121110));

Widget _over(Widget back, Widget front) => Stack(fit: StackFit.expand, children: [back, front]);

Widget _timing(ValueNotifier<Duration> value, {required VoidCallback onClose, Widget back = _plain}) => _over(
  back,
  ValueListenableBuilder<Duration>(
    valueListenable: value,
    builder: (context, v, _) => NgTimingBar(
      title: 'Subtitle timing',
      value: v,
      onChanged: (d) => value.value = d,
      onClose: onClose,
      sampleLine: 'I see you.',
    ),
  ),
);

Widget _picker({
  List<NgStreamOption> options = _streams,
  ValueChanged<NgStreamOption>? onPlay,
  VoidCallback? onClose,
  ValueChanged<NgStreamOption>? onMore,
  Widget back = _plain,
}) => _over(
  back,
  NgStreamPicker(
    title: 'Avatar',
    subtitle: '2009 · 3 streams ready, 1 not yet',
    options: options,
    onPlay: onPlay ?? (_) {},
    onClose: onClose ?? () {},
    onMore: onMore ?? (_) {},
  ),
);

Widget _mini(
  Size canvas, {
  VoidCallback? onPlayPause,
  VoidCallback? onNext,
  VoidCallback? onOpen,
  Widget back = _plain,
  bool art = false,
}) => Builder(
  builder: (context) => Stack(
    fit: StackFit.expand,
    children: [
      back,
      NgMiniPlayer.positioned(
        context,
        canvas,
        NgMiniPlayer(
          title: 'Be at Peace with Yourself',
          artist: 'Bill Fay · Life Is People',
          coverPath: art ? avatarArt : null,
          playing: true,
          progress: .42,
          onPlayPause: onPlayPause ?? () {},
          onNext: onNext ?? () {},
          onOpen: onOpen ?? () {},
          image: art ? playerArt : null,
        ),
      ),
    ],
  ),
);

FocusNode _nodeLabelled(String label) =>
    FocusManager.instance.rootScope.descendants.firstWhere((n) => n.debugLabel == label);

/// OK down and up, then past the 80 ms pressed frame.
Future<void> _ok(WidgetTester tester) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.enter);
  await tester.pump(const Duration(milliseconds: 100));
}

Future<void> _key(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pump();
}

void main() {
  setUpAll(() async {
    LocaleSettings.setLocaleSync(AppLocale.en);
    await loadNgFonts();
  });

  group('goldens', () {
    for (final (canvas, suffix) in _canvases) {
      testWidgets('playback details$suffix', (tester) async {
        await BoardArt.prepare(tester, [avatarArt]);
        final stats = ValueNotifier<NgPlaybackStats>(_stats);
        addTearDown(stats.dispose);
        await pumpCanvas(
          tester,
          _over(playerFrame(avatarArt), NgStatsPanel(stats: stats)),
          canvas: canvas,
          golden: true,
        );
        await expectCanvas('s3c-player-stats$suffix');
      });

      testWidgets('timing bar$suffix', (tester) async {
        await BoardArt.prepare(tester, [avatarArt]);
        final value = ValueNotifier<Duration>(const Duration(milliseconds: 250));
        addTearDown(value.dispose);
        await pumpCanvas(
          tester,
          _timing(value, onClose: () {}, back: playerFrame(avatarArt)),
          canvas: canvas,
          golden: true,
        );
        await tester.pump(const Duration(milliseconds: 300));
        expect(focusLabel(), 'ng-timing-value');
        await expectCanvas('s3c-player-timing$suffix');
      });

      testWidgets('stream picker$suffix', (tester) async {
        await BoardArt.prepare(tester, [avatarArt]);
        await pumpCanvas(tester, _picker(back: playerFrame(avatarArt)), canvas: canvas, golden: true);
        await tester.pump(const Duration(milliseconds: 300));
        expect(focusLabel(), 'ng-streams-row-s1');
        await expectCanvas('s3c-player-streams$suffix');
      });

      testWidgets('mini player$suffix', (tester) async {
        await BoardArt.prepare(tester, [avatarArt]);
        await pumpCanvas(
          tester,
          _mini(canvas, back: playerFrame(avatarArt), art: true),
          canvas: canvas,
          golden: true,
        );
        // The board draws Play/Pause focused.
        _nodeLabelled('ng-mini-play').requestFocus();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await expectCanvas('s3c-player-mini$suffix');
      });
    }
  });

  group('playback details', () {
    testWidgets('shows the eight lines and takes no focus', (tester) async {
      final stats = ValueNotifier<NgPlaybackStats>(_stats);
      addTearDown(stats.dispose);
      await pumpCanvas(tester, _over(_plain, NgStatsPanel(stats: stats)));
      await tester.pump();
      expect(find.text('Playback details'), findsOneWidget);
      for (final (label, value) in _stats.lines) {
        expect(find.text(label), findsOneWidget);
        expect(find.text(value), findsOneWidget);
      }
      expect(focusLabel(), isNot(startsWith('ng-')));

      stats.value = const NgPlaybackStats(lines: [('Buffer', '12 s ahead')]);
      await tester.pump();
      expect(find.text('12 s ahead'), findsOneWidget);
      expect(find.text('38 s ahead'), findsNothing);
    });
  });

  group('timing bar', () {
    testWidgets('Right adds 50 ms, a repeat adds 500 ms, OK resets, Back closes', (tester) async {
      final value = ValueNotifier<Duration>(Duration.zero);
      addTearDown(value.dispose);
      var closed = 0;
      await pumpCanvas(tester, _timing(value, onClose: () => closed++));
      await tester.pump();
      expect(focusLabel(), 'ng-timing-value');
      expect(find.text('0.00 s'), findsOneWidget);
      expect(find.text('I see you.'), findsOneWidget);

      await _key(tester, LogicalKeyboardKey.arrowRight);
      expect(value.value, const Duration(milliseconds: 50));
      expect(find.text('+0.05 s'), findsOneWidget);

      // A held key: the first press is 50 ms, each repeat 500 ms.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowRight);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(value.value, const Duration(milliseconds: 600));
      expect(find.text('+0.60 s'), findsOneWidget);

      await _ok(tester);
      expect(value.value, Duration.zero);
      expect(find.text('0.00 s'), findsOneWidget);
      expect(closed, 0);

      await _key(tester, LogicalKeyboardKey.arrowLeft);
      await _key(tester, LogicalKeyboardKey.arrowLeft);
      expect(value.value, const Duration(milliseconds: -100));
      expect(find.text('-0.10 s'), findsOneWidget);

      // Up does nothing; the box stays the only stop.
      await _key(tester, LogicalKeyboardKey.arrowUp);
      expect(focusLabel(), 'ng-timing-value');
      expect(closed, 0);

      // Back closes and keeps the value; so does Down.
      await _key(tester, LogicalKeyboardKey.escape);
      expect(closed, 1);
      expect(value.value, const Duration(milliseconds: -100));
      await _key(tester, LogicalKeyboardKey.arrowDown);
      expect(closed, 2);
      expect(value.value, const Duration(milliseconds: -100));
    });

    test('value text', () {
      expect(NgExtrasStrings.timingValue(const Duration(milliseconds: 350)), '+0.35 s');
      expect(NgExtrasStrings.timingValue(const Duration(milliseconds: -100)), '-0.10 s');
      expect(NgExtrasStrings.timingValue(Duration.zero), '0.00 s');
      expect(NgExtrasStrings.timingValue(const Duration(milliseconds: 1250)), '+1.25 s');
    });
  });

  group('stream picker', () {
    testWidgets('opens on the best ready non-3D row and OK plays it', (tester) async {
      final played = <String>[];
      // A stream that is not ready and a 3D one come first: neither takes the starting focus.
      final options = [_streams[6], _streams[7], ..._streams.sublist(0, 6)];
      await pumpCanvas(tester, _picker(options: options, onPlay: (o) => played.add(o.id)));
      await tester.pump();
      expect(focusLabel(), 'ng-streams-row-s1');
      expect(find.text('Avatar'), findsOneWidget);
      expect(find.text('2009 · 3 streams ready, 1 not yet'), findsOneWidget);
      expect(find.text('Dolby Atmos 7.1 · 48 GB · Real-Debrid · Ready'), findsOneWidget);
      expect(find.text('DTS-HD MA 5.1 · 22.4 GB · TorBox · Not ready'), findsOneWidget);

      await _ok(tester);
      expect(played, ['s1']);

      await _key(tester, LogicalKeyboardKey.arrowDown);
      expect(focusLabel(), 'ng-streams-row-s2');
      await _ok(tester);
      expect(played, ['s1', 's2']);
    });

    testWidgets('3D is listed last', (tester) async {
      final options = [_streams[7], _streams[0], _streams[3]];
      await pumpCanvas(tester, _picker(options: options));
      await tester.pump();
      final y3d = tester.getTopLeft(find.text('1080p · 3D')).dy;
      for (final o in options.where((o) => !o.stereo3d)) {
        expect(tester.getTopLeft(find.text(o.title)).dy, lessThan(y3d), reason: o.title);
      }
    });

    testWidgets('Up from the first row reaches the chips; Ready now hides rows that are not ready', (tester) async {
      await pumpCanvas(tester, _picker());
      await tester.pump();
      expect(focusLabel(), 'ng-streams-row-s1');
      expect(find.text('All 8'), findsOneWidget);
      expect(find.text('Ready now 7'), findsOneWidget);
      expect(find.text('4K 3'), findsOneWidget);
      expect(find.text('HD 5'), findsOneWidget);

      await _key(tester, LogicalKeyboardKey.arrowUp);
      expect(focusLabel(), 'ng-streams-chip-all');
      // No wrap at the left end, nothing above the chips.
      await _key(tester, LogicalKeyboardKey.arrowLeft);
      await _key(tester, LogicalKeyboardKey.arrowUp);
      expect(focusLabel(), 'ng-streams-chip-all');

      await _key(tester, LogicalKeyboardKey.arrowRight);
      expect(focusLabel(), 'ng-streams-chip-ready');
      expect(find.text('4K · HDR10+'), findsOneWidget);
      await _ok(tester);
      expect(find.text('4K · HDR10+'), findsNothing);
      expect(find.text('4K · Dolby Vision'), findsOneWidget);
      expect(find.text('1080p · 3D'), findsOneWidget);

      // The 4K chip: only the 4K rows that are left.
      await _key(tester, LogicalKeyboardKey.arrowRight);
      expect(focusLabel(), 'ng-streams-chip-uhd');
      await _ok(tester);
      expect(find.text('4K · HDR10+'), findsOneWidget);
      expect(find.text('1080p · Remux'), findsNothing);

      // Down returns to the rows.
      await _key(tester, LogicalKeyboardKey.arrowDown);
      expect(focusLabel(), 'ng-streams-row-s1');
    });

    testWidgets('Hold OK calls onMore, Back closes', (tester) async {
      final played = <String>[];
      final more = <String>[];
      var closed = 0;
      await pumpCanvas(
        tester,
        _picker(onPlay: (o) => played.add(o.id), onMore: (o) => more.add(o.id), onClose: () => closed++),
      );
      await tester.pump();
      expect(focusLabel(), 'ng-streams-row-s1');

      await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
      await tester.pump(const Duration(milliseconds: 600));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
      await tester.pump(const Duration(milliseconds: 100));
      expect(more, ['s1']);
      expect(played, isEmpty);

      await _key(tester, LogicalKeyboardKey.escape);
      expect(closed, 1);
    });
  });

  group('mini player', () {
    testWidgets('focus order is cover, play, next and each callback fires', (tester) async {
      final calls = <String>[];
      await pumpCanvas(
        tester,
        _mini(
          boardCanvas,
          onOpen: () => calls.add('open'),
          onPlayPause: () => calls.add('playPause'),
          onNext: () => calls.add('next'),
        ),
      );
      await tester.pump();
      // The bar never takes focus by itself.
      expect(focusLabel(), isNot(startsWith('ng-mini')));
      expect(find.text('Be at Peace with Yourself'), findsOneWidget);
      expect(find.text('Bill Fay · Life Is People'), findsOneWidget);

      _nodeLabelled('ng-mini-cover').requestFocus();
      await tester.pump();
      expect(focusLabel(), 'ng-mini-cover');
      await _ok(tester);
      expect(calls, ['open']);

      // No wrap at the left end.
      await _key(tester, LogicalKeyboardKey.arrowLeft);
      expect(focusLabel(), 'ng-mini-cover');

      await _key(tester, LogicalKeyboardKey.arrowRight);
      expect(focusLabel(), 'ng-mini-play');
      await _ok(tester);
      expect(calls, ['open', 'playPause']);

      await _key(tester, LogicalKeyboardKey.arrowRight);
      expect(focusLabel(), 'ng-mini-next');
      await _ok(tester);
      expect(calls, ['open', 'playPause', 'next']);

      // No wrap at the right end; Left walks back.
      await _key(tester, LogicalKeyboardKey.arrowRight);
      expect(focusLabel(), 'ng-mini-next');
      await _key(tester, LogicalKeyboardKey.arrowLeft);
      expect(focusLabel(), 'ng-mini-play');
      await _key(tester, LogicalKeyboardKey.arrowLeft);
      expect(focusLabel(), 'ng-mini-cover');

      await tester.pump(const Duration(milliseconds: 300));
    });
  });
}
