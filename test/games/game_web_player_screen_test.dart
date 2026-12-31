import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/screens/games/game_web_player_screen.dart';
import 'package:plezy/screens/games/romm_web_surface.dart';

void main() {
  group('Linux WebRTC receiver', () {
    final calls = <MethodCall>[];
    setUp(() {
      calls.clear();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        RommWebSurface.channel,
        (call) async {
          calls.add(call);
          return null;
        },
      );
    });

    testWidgets('RomM room opens on its loopback origin without an invite control bridge', (tester) async {
      final room = Uri.parse('http://127.0.0.1:19001/room');
      final key = GlobalKey<RommWebSurfaceState>();
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: RommWebSurface(
            key: key,
            url: room,
            permits: (url) => url.origin == room.origin,
            onError: () => fail('room failed to open'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final open = calls.singleWhere((call) => call.method == 'open');
      expect(open.arguments['origin'], room.origin);
      expect(open.arguments['remotePlayer'], isNull);
      await key.currentState!.signalLeave('document.title');
      expect(calls.map((call) => call.method), isNot(contains('signalLeave')));
    });

    for (final steam in [false, true]) {
      testWidgets('${steam ? "Steam" : "Moonlight"} disconnects the gateway before closing the invite', (tester) async {
        await tester.runAsync(() => LocaleSettings.setLocale(AppLocale.en));
        await tester.pumpWidget(
          TranslationProvider(
            child: MaterialApp(home: GameWebPlayerScreen(steam: steam)),
          ),
        );
        final path = steam ? '/' : '/moonlight';
        await tester.enterText(find.byType(EditableText), 'https://play.example$path#${'a' * 64}');
        await tester.tap(find.byType(FilledButton));
        await tester.pumpAndSettle();
        final open = calls.singleWhere((call) => call.method == 'open');
        expect(open.arguments['remotePlayer'], 1);
        expect(open.arguments['origin'], 'https://play.example');
        await tester.tap(find.text(t.games.disconnect));
        await tester.pumpAndSettle();
        final leave = calls.singleWhere((call) => call.method == 'signalLeave');
        expect(leave.arguments['owner'], open.arguments['owner']);
        expect(leave.arguments['script'], contains('disconnect'));
        expect(calls.map((call) => call.method), containsAllInOrder(['open', 'signalLeave', 'close']));
        expect(find.byType(EditableText), findsOneWidget);
      });
    }
  }, skip: !Platform.isLinux);
}
