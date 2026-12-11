import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/focus/input_mode_tracker.dart';
import 'package:plezy/navigation/ui_hooks.dart';
import 'package:plezy/ng/tv/kit/ng_progress.dart';
import 'package:plezy/ng/tv/kit/ng_states.dart';
import 'package:plezy/ng/tv/onboarding/ng_onb_routes.dart';
import 'package:plezy/screens/libraries/content_state_builder.dart';
import 'package:plezy/screens/libraries/state_messages.dart';
import 'package:plezy/utils/insecure_connection_consent.dart';
import 'package:plezy/utils/update_dialog.dart';
import 'package:plezy/screens/sources/source_notes_screen.dart';
import 'package:plezy/utils/dialogs.dart';
import 'package:plezy/widgets/app_brand.dart';
import 'package:plezy/widgets/loading_indicator_box.dart';

import '../../test_helpers/theme.dart';
import '../kit/kit_board.dart' show loadNgFonts;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadNgFonts);
  setUp(() {
    UiHooks.tvScreens = null;
    LocaleSettings.setLocaleSync(AppLocale.en);
  });
  tearDown(() => UiHooks.tvScreens = null);

  Future<BuildContext> mount(WidgetTester tester, Widget body) async {
    late BuildContext captured;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: const [testMonoTokens]),
        home: Scaffold(
          body: Builder(
            builder: (context) {
              captured = context;
              return body;
            },
          ),
        ),
      ),
    );
    return captured;
  }

  testWidgets('empty and error states are the NG state block with a focusable action; without the hook they are his', (
    tester,
  ) async {
    var taps = 0;
    var back = 0;
    await mount(tester, const SizedBox());
    await mount(
      tester,
      Column(
        children: [
          Expanded(
            child: EmptyStateWidget(
              message: 'Nothing here',
              subtitle: 'Add something',
              actionLabel: 'Add',
              onAction: () => taps++,
            ),
          ),
        ],
      ),
    );
    expect(find.byType(NgStateBlock), findsNothing, reason: 'no TV hook: his widget');

    UiHooks.tvScreens = ngTvScreens;
    await mount(
      tester,
      Column(
        children: [
          Expanded(
            child: ErrorStateWidget(
              message: 'Could not load',
              retryLabel: 'Retry',
              onRetry: () => taps++,
              onActionBack: () => back++,
              actionAutofocus: true,
            ),
          ),
        ],
      ),
    );
    await tester.pump();
    expect(find.byType(NgStateBlock), findsOneWidget);
    expect(find.text('Could not load'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect(taps, 1, reason: 'OK on the autofocused action');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(back, 1, reason: 'his Back callback still gets Back');
  });

  testWidgets('the busy spinner is the NG spinner, in pages, rows and the loading dialog', (tester) async {
    UiHooks.tvScreens = ngTvScreens;
    await mount(tester, const Column(children: [AppLoadingIndicator(), LoadingIndicatorBox()]));
    expect(find.byType(NgSpinner), findsNWidgets(2));
    expect(find.byType(CircularProgressIndicator), findsNothing);
    final context = tester.element(find.byType(AppLoadingIndicator));
    showLoadingDialog(context);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(NgSpinner), findsNWidgets(3));
    expect(find.byType(CircularProgressIndicator), findsNothing);
    Navigator.of(context).pop();
    await tester.pump(const Duration(milliseconds: 400));
  });

  testWidgets('server error notices use the NG dialog; the transcode choice still answers', (tester) async {
    UiHooks.tvScreens = ngTvScreens;
    final context = await mount(tester, const SizedBox.expand());
    final unreadable = showMediaUnreadableDialog(context);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text(t.messages.mediaUnreadableTitle), findsOneWidget);
    expect(find.text(t.messages.mediaUnreadableBody), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
    await tester.tap(find.text(t.common.close));
    await tester.pump(const Duration(milliseconds: 400));
    await unreadable;

    final limit = showServerLimitDialog(context, offerTranscode: true);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text(t.messages.serverLimitTranscode));
    await tester.pump(const Duration(milliseconds: 400));
    expect(await limit, isTrue);

    final close = showServerLimitDialog(context, offerTranscode: true);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text(t.common.close));
    await tester.pump(const Duration(milliseconds: 400));
    expect(await close, isFalse);

    unawaited(showServerBusyDialog(context));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text(t.messages.serverBusyTitle), findsOneWidget);
    await tester.tap(find.text(t.common.close));
    await tester.pump(const Duration(milliseconds: 400));
    unawaited(showPlaybackNotAllowedDialog(context));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text(t.messages.playbackNotAllowedTitle), findsOneWidget);
    await tester.tap(find.text(t.common.close));
    await tester.pump(const Duration(milliseconds: 400));
  });

  testWidgets('insecure consent and the update notice use the NG dialog and answer by button', (tester) async {
    UiHooks.tvScreens = ngTvScreens;
    final context = await mount(tester, const SizedBox.expand());
    final deny = confirmInsecureConnection(context, 'http://example.test:8096');
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(AlertDialog), findsNothing);
    await tester.tap(find.text(t.common.cancel));
    await tester.pump(const Duration(milliseconds: 400));
    expect(await deny, isFalse);
    final allow = confirmInsecureConnection(context, 'http://example.test:8096');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text(t.addServer.allowHttp));
    await tester.pump(const Duration(milliseconds: 400));
    expect(await allow, isTrue);

    final update = showUpdateAvailableDialog(
      context,
      {'latestVersion': '9.9.9', 'currentVersion': '1.0.0', 'releaseUrl': 'https://example.test/r'},
      title: 'Update',
      dismissLabel: 'Later',
    );
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Update'), findsOneWidget);
    await tester.tap(find.text('Later'));
    await tester.pump(const Duration(milliseconds: 400));
    await update;
  });

  testWidgets('the continuation footer is the NG spinner, then the NG error block with Retry', (tester) async {
    UiHooks.tvScreens = ngTvScreens;
    var retries = 0;
    final node = FocusNode();
    addTearDown(node.dispose);
    Widget footer(Object? error) => MaterialApp(
      theme: ThemeData(extensions: const [testMonoTokens]),
      home: Scaffold(
        body: CustomScrollView(
          slivers: [
            ContinuationStatusSliver(
              error: error,
              onRetry: () => retries++,
              retryFocusNode: node,
              errorContext: 'items',
            ),
          ],
        ),
      ),
    );
    await tester.pumpWidget(footer(null));
    expect(find.byType(NgSpinner), findsOneWidget);
    await tester.pumpWidget(footer(Exception('x')));
    await tester.pump();
    expect(find.byType(NgStateBlock), findsOneWidget);
    await tester.tap(find.text(t.common.retry));
    expect(retries, 1);
  });

  testWidgets('a source note is asked in the NG text dialog and returns what was typed', (tester) async {
    UiHooks.tvScreens = ngTvScreens;
    final context = await mount(tester, const SizedBox.expand());
    final answer = editSourceNote(context, initial: 'first');
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text(t.fileSources.note), findsWidgets);
    await tester.tap(find.text(t.fileSources.save));
    await tester.pump(const Duration(milliseconds: 400));
    expect(await answer, 'first');
  });

  testWidgets('system Back on the state block action reaches onBack', (tester) async {
    UiHooks.tvScreens = ngTvScreens;
    var back = 0;
    final node = FocusNode();
    addTearDown(node.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: const [testMonoTokens]),
        home: Scaffold(
          body: InputModeTracker(
            child: StateMessageWidget(
              message: 'Nothing',
              actionLabel: 'Add',
              onAction: () {},
              actionFocusNode: node,
              actionAutofocus: true,
              onActionBack: () => back++,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(back, 1);
  });
}
