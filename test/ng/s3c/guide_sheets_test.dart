import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/models/livetv_channel.dart';
import 'package:plezy/models/livetv_program.dart';
import 'package:plezy/ng/core/livetv/ng_livetv_extras_model.dart';
import 'package:plezy/ng/tv/livetv/ng_guide_search.dart';
import 'package:plezy/ng/tv/livetv/ng_reorder_favorites.dart';
import 'package:plezy/ng/tv/theme/ng_tokens.dart';

import '../kit/kit_board.dart' show loadNgFonts;
import 's3c_board.dart';

LiveTvChannel _ch(String id, String title, String number) =>
    LiveTvChannel(key: id, identifier: id, callSign: id.toUpperCase(), title: title, number: number, serverId: 's1');

final List<LiveTvChannel> _channels = [
  _ch('kpix', 'KPIX CBS', '5'),
  _ch('kgo', 'KGO ABC', '7'),
  _ch('espn', 'ESPN', '201'),
];

final int _start = DateTime(2099, 1, 1, 21).millisecondsSinceEpoch ~/ 1000;

List<NgGuideHit> _hits() => [
  (
    channel: _channels[0],
    program: LiveTvProgram(key: 'daily', title: 'The Daily Show', beginsAt: _start, endsAt: _start + 1800),
  ),
  (
    channel: _channels[1],
    program: LiveTvProgram(key: 'news', title: 'Evening News', beginsAt: _start + 3600, endsAt: _start + 5400),
  ),
];

Future<void> _openSearch(
  WidgetTester tester,
  List<String> log, {
  Future<List<NgGuideHit>> Function(bool Function())? loader,
  bool golden = false,
}) async {
  await pumpCanvas(
    tester,
    Scaffold(backgroundColor: NgTokens.tv.base, body: const SizedBox.expand()),
    canvas: tvCanvas,
    golden: golden,
  );
  unawaited(
    showNgGuideSearch(
      tester.element(find.byType(Scaffold)),
      channels: _channels,
      loadPrograms: loader ?? (_) async => _hits(),
      onChannel: (c) => log.add('channel:${c.key}'),
      onProgram: (c, p) => log.add('program:${c.key}:${p.key}'),
    ),
  );
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump(const Duration(milliseconds: 400));
}

FavoriteChannel _fav(String id) => FavoriteChannel(id: id, source: 'plex', title: id.toUpperCase(), vcn: '1');

Future<void> _openReorder(
  WidgetTester tester,
  List<FavoriteChannel> favs,
  List<String> log, {
  bool golden = false,
}) async {
  await pumpCanvas(
    tester,
    Scaffold(backgroundColor: NgTokens.tv.base, body: const SizedBox.expand()),
    canvas: tvCanvas,
    golden: golden,
  );
  unawaited(
    showNgReorderFavorites(
      tester.element(find.byType(Scaffold)),
      favorites: favs,
      channelMap: const {},
      onReorder: (l) => log.add('order:${l.map((f) => f.id).join(',')}'),
      onRemove: (f) => log.add('remove:${f.id}'),
    ),
  );
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  setUpAll(loadNgFonts);

  group('guide search sheet', () {
    testWidgets('lists every channel before anything is typed', (tester) async {
      await _openSearch(tester, [], golden: true);
      expect(find.text('Search Guide'), findsOneWidget);
      expect(find.text('Channels'), findsOneWidget);
      expect(find.text('KPIX'), findsOneWidget);
      expect(find.text('ESPN'), findsOneWidget);
      expect(find.text('Programs'), findsNothing);
      await expectCanvas('s3c-live-guide-search-1200');
    });

    testWidgets('picking a channel closes the sheet and hands the channel back', (tester) async {
      final log = <String>[];
      await _openSearch(tester, log);
      await tester.tap(find.byKey(const ValueKey('ng-guide-ch-kgo')));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      expect(log, ['channel:kgo']);
      expect(find.text('Channels'), findsNothing);
    });

    testWidgets('keys type into the field; programmes appear and OK on one jumps to it', (tester) async {
      final log = <String>[];
      await _openSearch(tester, log);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyD, character: 'd');
      await tester.sendKeyEvent(LogicalKeyboardKey.keyA, character: 'a');
      await tester.pump();
      await tester.pump();
      expect(find.text('Programs'), findsOneWidget);
      expect(find.text('The Daily Show'), findsOneWidget);
      expect(find.text('Evening News'), findsNothing);
      await tester.tap(find.text('The Daily Show'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(log, ['program:kpix:daily']);
    });

    testWidgets('nothing found says so', (tester) async {
      await _openSearch(tester, []);
      for (final c in ['z', 'z', 'z']) {
        await tester.sendKeyEvent(LogicalKeyboardKey.keyZ, character: c);
      }
      await tester.pump();
      expect(find.textContaining('zzz'), findsWidgets);
      expect(find.text('Channels'), findsNothing);
    });
  });

  group('reorder favorites sheet', () {
    testWidgets('one row per favourite, with the hints', (tester) async {
      await _openReorder(tester, [_fav('abc'), _fav('def'), _fav('ghi')], [], golden: true);
      expect(find.text('Reorder Favorites'), findsOneWidget);
      expect(find.text('ABC'), findsOneWidget);
      expect(find.text('GHI'), findsOneWidget);
      await expectCanvas('s3c-live-reorder-favorites-1200');
    });

    testWidgets('OK picks a channel up, Down moves it, OK puts it down and saves the order', (tester) async {
      final log = <String>[];
      await _openReorder(tester, [_fav('abc'), _fav('def'), _fav('ghi')], log);
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pump();
      expect(find.text('Moving'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pump();
      expect(log, ['order:def,abc,ghi']);
    });

    testWidgets('Back while holding a channel puts it down and keeps the sheet open', (tester) async {
      final log = <String>[];
      await _openReorder(tester, [_fav('abc'), _fav('def')], log);
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump(const Duration(milliseconds: 400));
      expect(log, ['order:def,abc']);
      expect(find.text('Reorder Favorites'), findsOneWidget);
    });

    testWidgets('Hold OK removes the channel; the last one closes the sheet', (tester) async {
      final log = <String>[];
      await _openReorder(tester, [_fav('abc')], log);
      await tester.longPress(find.text('ABC'));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      expect(log, ['remove:abc']);
      expect(find.text('Reorder Favorites'), findsNothing);
    });
  });
}
