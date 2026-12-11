import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/navigation/ui_hooks.dart';
import 'package:plezy/ng/tv/onboarding/ng_onb_routes.dart';
import 'package:plezy/ng/tv/theme/ng_tokens.dart';
import 'package:plezy/screens/settings/settings_utils.dart';
import 'package:plezy/utils/dialogs.dart';

import '../kit/kit_board.dart' show loadNgFonts;
import 's3c_board.dart';

/// Keith's shared dialog helpers (confirm, one-line text, pick from a list) drawn by the TV front end through the
/// hooks, and left exactly as they were when no hook is set (dlg-01, dlg-04, dlg-05 patterns).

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

Future<void> _open(WidgetTester tester, {bool golden = false}) async {
  await pumpCanvas(tester, _page(), canvas: tvCanvas, golden: golden);
}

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

  testWidgets('confirm: with the hook the NG card asks, Enter on Keep says no', (tester) async {
    UiHooks.tvScreens = ngTvScreens;
    await _open(tester, golden: true);
    final answer = showConfirmDialog(
      _ctx,
      title: 'Delete this playlist?',
      message: 'The playlist is removed from the server.',
      confirmText: 'Delete',
      isDestructive: true,
      warning: 'Items stay in the library, but every household member loses this playlist and its order for good.',
    );
    await _settle(tester);
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Delete this playlist?'), findsOneWidget);
    expect(find.textContaining('every household member'), findsOneWidget);
    await expectCanvas('dialog-confirm-warning-1200');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await _settle(tester);
    expect(await answer, isFalse);
  });

  testWidgets('confirm: the destructive side answers yes', (tester) async {
    UiHooks.tvScreens = ngTvScreens;
    await _open(tester);
    final answer = showDeleteConfirmation(_ctx, title: 'Delete it?', message: 'Gone for good.');
    await _settle(tester);
    await tester.tap(find.text('Delete'));
    await _settle(tester);
    expect(await answer, isTrue);
  });

  testWidgets('confirm: no hook keeps his dialog', (tester) async {
    await _open(tester);
    final answer = showConfirmDialog(_ctx, title: 'Sure?', message: 'Really.', confirmText: 'Yes');
    await _settle(tester);
    expect(find.byType(AlertDialog), findsOneWidget);
    await tester.tap(find.text('Yes'));
    await _settle(tester);
    expect(await answer, isTrue);
  });

  testWidgets('text: a plain question opens the NG input dialog; one with a validator stays his', (tester) async {
    UiHooks.tvScreens = ngTvScreens;
    await _open(tester, golden: true);
    final plain = showTextInputDialog(_ctx, title: 'Rename playlist', labelText: 'Name', initialValue: 'Road trip');
    await _settle(tester);
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Rename playlist'), findsOneWidget);
    await expectCanvas('dialog-text-1200');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await _settle(tester);
    expect(await plain, isNull);

    final checked = showTextInputDialog(
      _ctx,
      title: 'Port',
      labelText: 'Port',
      validator: (v) => v.isEmpty ? 'Required' : null,
    );
    await _settle(tester);
    expect(find.byType(AlertDialog), findsOneWidget);
    await tester.tap(find.text(t.common.cancel));
    await _settle(tester);
    expect(await checked, isNull);
  });

  testWidgets('pick: the NG choice dialog answers with his value; a description keeps his dialog', (tester) async {
    UiHooks.tvScreens = ngTvScreens;
    await _open(tester, golden: true);
    final pick = showOptionPickerDialog<String>(
      _ctx,
      title: 'Sort by',
      options: const [
        (icon: null, label: 'Title', value: 'title'),
        (icon: null, label: 'Year', value: 'year'),
        (icon: null, label: 'Added', value: 'added'),
      ],
    );
    await _settle(tester);
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Sort by'), findsOneWidget);
    await expectCanvas('dialog-choice-1200');
    await tester.tap(find.text('Year'));
    await _settle(tester);
    expect(await pick, 'year');

    final described = showOptionPickerDialog<String>(
      _ctx,
      title: 'Sort by',
      description: 'Pick one',
      options: const [(icon: null, label: 'Title', value: 'title')],
    );
    await _settle(tester);
    expect(find.text('Pick one'), findsOneWidget);
    await tester.tap(find.text('Title'));
    await _settle(tester);
    expect(await described, 'title');
  });

  testWidgets('settings pick: a short list goes to the NG dialog, a long or described one to the NG side sheet', (
    tester,
  ) async {
    UiHooks.tvScreens = ngTvScreens;
    await _open(tester);
    final short = showSelectionDialog<String>(
      context: _ctx,
      title: 'Buffer size',
      currentValue: 'b',
      options: const [
        DialogOption(value: 'a', title: '64 MB'),
        DialogOption(value: 'b', title: '128 MB'),
        DialogOption(value: 'c', title: '256 MB'),
      ],
    );
    await _settle(tester);
    expect(find.byType(AlertDialog), findsNothing);
    await tester.tap(find.text('64 MB'));
    await _settle(tester);
    expect((await short)?.value, 'a');

    final long = showSelectionDialog<int>(
      context: _ctx,
      title: 'Language',
      currentValue: 0,
      options: [for (var i = 0; i < 9; i++) DialogOption(value: i, title: 'Language $i')],
    );
    await _settle(tester);
    expect(find.byType(AlertDialog), findsNothing, reason: 'a long list is the NG side sheet');
    await tester.tap(find.text('Language 3'));
    await _settle(tester);
    expect((await long)?.value, 3);

    final described = showSelectionDialog<int>(
      context: _ctx,
      title: 'Forced subtitles',
      description: 'Which forced subtitles to use',
      currentValue: 0,
      options: const [
        DialogOption(value: 0, title: 'Prefer forced', subtitle: 'Uses them when they exist'),
        DialogOption(value: 1, title: 'Only forced', subtitle: 'Never shows full subtitles'),
      ],
    );
    await _settle(tester);
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Which forced subtitles to use'), findsOneWidget);
    expect(find.text('Never shows full subtitles'), findsOneWidget);
    await tester.tap(find.text('Only forced'));
    await _settle(tester);
    expect((await described)?.value, 1);
  });
}
