import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/navigation/ui_hooks.dart';
import 'package:plezy/ng/tv/kit/ng_progress.dart';
import 'package:plezy/ng/tv/kit/ng_states.dart';
import 'package:plezy/ng/tv/onboarding/ng_onb_routes.dart';
import 'package:plezy/screens/libraries/state_messages.dart';
import 'package:plezy/utils/dialogs.dart';
import 'package:plezy/widgets/app_brand.dart';
import 'package:plezy/widgets/loading_indicator_box.dart';

import '../../test_helpers/theme.dart';
import '../kit/kit_board.dart' show loadNgFonts;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadNgFonts);
  setUp(() => LocaleSettings.setLocaleSync(AppLocale.en));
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
}
