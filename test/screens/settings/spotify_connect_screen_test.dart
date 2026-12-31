import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/profiles/active_profile_provider.dart';
import 'package:plezy/screens/settings/spotify_connect_screen.dart';
import 'package:plezy/services/music/spotify_connect.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:provider/provider.dart';

import '../../test_helpers/prefs.dart';

class _Profile extends Fake with ChangeNotifier implements ActiveProfileProvider {
  @override
  String activeId = 'first';
  void change() {
    activeId = 'second';
    notifyListeners();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => LocaleSettings.setLocaleSync(AppLocale.en));
  setUp(() async {
    resetSharedPreferencesForTest();
    await SettingsService.getInstance();
  });
  Future<_Profile> open(WidgetTester tester, Future<http.Response> Function(http.Request) server) async {
    final profile = _Profile();
    addTearDown(profile.dispose);
    await tester.pumpWidget(
      ChangeNotifierProvider<ActiveProfileProvider>.value(
        value: profile,
        child: TranslationProvider(
          child: MaterialApp(
            theme: monoTheme(MonoPalette.light),
            home: SpotifyConnectScreen(connect: (token) => SpotifyConnect(token, client: MockClient(server))),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester.widget<EditableText>(find.byWidgetPredicate((w) => w is EditableText && !w.readOnly)).obscureText,
      isTrue,
    );
    await tester.enterText(
      find.byWidgetPredicate((w) => w is EditableText && !w.readOnly),
      'session-only-test-credential',
    );
    await tester.tap(find.text(t.common.connect));
    await tester.pump();
    return profile;
  }

  testWidgets('select a player, search, play and disconnect', (tester) async {
    final calls = <http.Request>[];
    await open(tester, (request) async {
      calls.add(request);
      if (request.url.path.endsWith('devices')) {
        return http.Response('{"devices":[{"id":"desk","name":"Office","is_restricted":false}]}', 200);
      }
      if (request.url.path.endsWith('search')) {
        return http.Response('{"tracks":{"items":[{"id":"1234567890123456789012","name":"Example Track"}]}}', 200);
      }
      return http.Response('', 204);
    });
    await tester.pumpAndSettle();
    await tester.tap(find.text('Office'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byWidgetPredicate((w) => w is EditableText && !w.readOnly), 'Example');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Example Track'));
    await tester.pumpAndSettle();
    expect(calls.last.url.queryParameters['device_id'], 'desk');
    expect(jsonDecode(calls.last.body), {
      'uris': ['spotify:track:1234567890123456789012'],
    });
    await tester.tap(find.text(t.common.disconnect));
    await tester.pumpAndSettle();
    expect(
      tester.widget<EditableText>(find.byWidgetPredicate((w) => w is EditableText && !w.readOnly)).controller.text,
      isEmpty,
    );
    expect(find.text('Example Track'), findsNothing);
  });
  testWidgets('changing profile discards pending device responses and clears the token', (tester) async {
    final pending = Completer<http.Response>();
    final profile = await open(tester, (_) => pending.future);
    profile.change();
    await tester.pump();
    pending.complete(http.Response('{"devices":[{"id":"old","name":"Previous device","is_restricted":false}]}', 200));
    await tester.pump(const Duration(seconds: 16));
    await tester.pumpAndSettle();
    expect(find.text('Previous device'), findsNothing);
    expect(find.text(t.common.connect), findsOneWidget);
    expect(
      tester.widget<EditableText>(find.byWidgetPredicate((w) => w is EditableText && !w.readOnly)).controller.text,
      isEmpty,
    );
  });
  testWidgets('expired credentials are discarded', (tester) async {
    await open(tester, (_) async => http.Response('private server error', 401));
    await tester.pumpAndSettle();
    expect(find.text('private server error'), findsNothing);
    expect(find.text(t.errors.invalidToken), findsOneWidget);
    expect(find.text(t.common.connect), findsOneWidget);
  });
}
