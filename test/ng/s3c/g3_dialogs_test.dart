import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/navigation/ui_hooks.dart';
import 'package:plezy/ng/tv/onboarding/ng_onb_routes.dart';
import 'package:plezy/ng/tv/theme/ng_tokens.dart';
import 'package:plezy/utils/dialogs.dart';
import 'package:plezy/widgets/dialog_action_button.dart';

import '../kit/kit_board.dart' show loadNgFonts;
import 's3c_board.dart';

/// G3: his AlertDialog/SimpleDialog in the NG card (tvShell) and the form dialog around his own widgets.

late BuildContext _ctx;

Widget _page() => Scaffold(
  backgroundColor: NgTokens.tv.base,
  body: Builder(
    builder: (context) {
      _ctx = context;
      return const SizedBox.expand();
    },
  ),
);

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  setUpAll(() async {
    await loadNgFonts();
    LocaleSettings.setLocaleSync(AppLocale.en);
  });
  tearDown(() => UiHooks.tvScreens = null);

  testWidgets('AlertDialog with tvShell: NG card, his buttons become pills and still answer', (tester) async {
    UiHooks.tvScreens = ngTvScreens;
    await pumpCanvas(tester, _page(), canvas: tvCanvas);
    final answer = showScopedDialog<bool>(
      context: _ctx,
      tvShell: true,
      builder: (c) => AlertDialog(
        title: const Text('Save and sync?'),
        content: const Text('Your progress is stored on the server.'),
        actions: [
          DialogActionButton(autofocus: true, onPressed: () => Navigator.pop(c, false), label: 'Cancel'),
          DialogActionButton(onPressed: () => Navigator.pop(c, true), label: 'Save', isPrimary: true),
        ],
      ),
    );
    await _settle(tester);
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Save and sync?'), findsOneWidget);
    expect(find.text('Your progress is stored on the server.'), findsOneWidget);
    await tester.tap(find.text('Save'));
    await _settle(tester);
    expect(await answer, true);
  });

  testWidgets('without the hook his AlertDialog stays; SimpleDialog options become rows', (tester) async {
    await pumpCanvas(tester, _page(), canvas: tvCanvas);
    unawaited(
      showScopedDialog<String>(
        context: _ctx,
        tvShell: true,
        builder: (c) => AlertDialog(title: const Text('Old'), content: const Text('x'), actions: const []),
      ),
    );
    await _settle(tester);
    expect(find.byType(AlertDialog), findsOneWidget);
    Navigator.of(_ctx).pop();
    await _settle(tester);

    UiHooks.tvScreens = ngTvScreens;
    final pick = showScopedDialog<String>(
      context: _ctx,
      tvShell: true,
      builder: (c) => SimpleDialog(
        title: const Text('Locate folder'),
        children: [SimpleDialogOption(onPressed: () => Navigator.pop(c, '/a'), child: const Text('/a'))],
      ),
    );
    await _settle(tester);
    expect(find.byType(SimpleDialog), findsNothing);
    await tester.tap(find.text('/a'));
    await _settle(tester);
    expect(await pick, '/a');
  });

  testWidgets('form dialog: his switch inside the NG card, Save answers true, Back false, no hook null', (
    tester,
  ) async {
    await pumpCanvas(tester, _page(), canvas: tvCanvas);
    expect(await showTvFormDialog(_ctx, title: 'Feed', body: const SizedBox(), confirmLabel: 'Save'), isNull);

    UiHooks.tvScreens = ngTvScreens;
    var on = false;
    final form = StatefulBuilder(
      builder: (context, set) =>
          SwitchListTile(title: const Text('Wi-Fi only'), value: on, onChanged: (v) => set(() => on = v)),
    );
    final saved = showTvFormDialog(_ctx, title: 'Feed', body: form, confirmLabel: 'Save');
    await _settle(tester);
    expect(find.text('Feed'), findsOneWidget);
    await tester.tap(find.text('Wi-Fi only'));
    await tester.pump();
    expect(on, isTrue);
    await tester.tap(find.text('Save'));
    await _settle(tester);
    expect(await saved, true);

    final cancelled = showTvFormDialog(_ctx, title: 'Feed', body: form, confirmLabel: 'Save');
    await _settle(tester);
    await tester.tap(find.text(t.common.cancel));
    await _settle(tester);
    expect(await cancelled, false);
  });

  testWidgets('a disabled button or option stays disabled in the NG card', (tester) async {
    UiHooks.tvScreens = ngTvScreens;
    await pumpCanvas(tester, _page(), canvas: tvCanvas);
    var answered = false;
    unawaited(
      showScopedDialog<bool>(
        context: _ctx,
        tvShell: true,
        builder: (c) => AlertDialog(
          title: const Text('Locked'),
          content: const Text('Wait'),
          actions: [
            const DialogActionButton(onPressed: null, label: 'Go'),
            TextButton(onPressed: null, child: const Text('Skip')),
          ],
        ),
      ).then((_) => answered = true),
    );
    await _settle(tester);
    await tester.tap(find.text('Go'));
    await _settle(tester);
    await tester.tap(find.text('Skip'));
    await _settle(tester);
    expect(find.text('Locked'), findsOneWidget);
    expect(answered, isFalse);
    Navigator.of(_ctx).pop();
    await _settle(tester);
    answered = false;

    unawaited(
      showScopedDialog<String>(
        context: _ctx,
        tvShell: true,
        builder: (c) => SimpleDialog(
          title: const Text('Pick'),
          children: const [SimpleDialogOption(onPressed: null, child: Text('/off'))],
        ),
      ).then((_) => answered = true),
    );
    await _settle(tester);
    await tester.tap(find.text('/off'));
    await _settle(tester);
    expect(find.text('Pick'), findsOneWidget);
    expect(answered, isFalse);
  });

  testWidgets('a StatefulBuilder dialog gets the NG card and setState still rebuilds it', (tester) async {
    UiHooks.tvScreens = ngTvScreens;
    await pumpCanvas(tester, _page(), canvas: tvCanvas);
    final answer = showScopedDialog<int>(
      context: _ctx,
      tvShell: true,
      builder: (c) {
        var n = 0;
        return StatefulBuilder(
          builder: (c, update) => AlertDialog(
            title: const Text('Counter'),
            content: Text('Count $n'),
            actions: [
              DialogActionButton(onPressed: () => update(() => n++), label: 'More'),
              DialogActionButton(onPressed: () => Navigator.pop(c, n), label: 'Done'),
            ],
          ),
        );
      },
    );
    await _settle(tester);
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Count 0'), findsOneWidget);
    await tester.tap(find.text('More'));
    await _settle(tester);
    expect(find.text('Count 1'), findsOneWidget);
    await tester.tap(find.text('Done'));
    await _settle(tester);
    expect(await answer, 1);
  });
}
