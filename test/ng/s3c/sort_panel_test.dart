import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/media_sort.dart';
import 'package:plezy/ng/tv/library/ng_sort_panel.dart';
import 'package:plezy/ng/tv/theme/ng_tokens.dart';

import '../kit/kit_board.dart' show loadNgFonts;
import 's3c_board.dart';

/// The Sort by panel over his sort options (dlg-05).

late BuildContext _ctx;

const _options = [
  MediaSort(key: 'titleSort', title: 'Title'),
  MediaSort(key: 'year', title: 'Year', defaultDirection: 'desc'),
  MediaSort(key: 'addedAt', title: 'Date added', defaultDirection: 'desc'),
  MediaSort(key: 'rating', title: 'Rating', defaultDirection: 'desc'),
];

Future<void> _open(
  WidgetTester tester, {
  MediaSort? selected,
  bool descending = false,
  List<(String, bool)>? log,
  List<String>? cleared,
  bool golden = false,
}) async {
  await pumpCanvas(
    tester,
    Scaffold(
      backgroundColor: NgTokens.tv.base,
      body: Builder(
        builder: (context) {
          _ctx = context;
          return const SizedBox.expand();
        },
      ),
    ),
    canvas: tvCanvas,
    golden: golden,
  );
  unawaited(
    showNgSortPanel(
      _ctx,
      options: _options,
      selected: selected,
      descending: descending,
      onChanged: (sort, d) => log?.add((sort.key, d)),
      onClear: cleared == null ? null : () => cleared.add('clear'),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  setUpAll(() async {
    await loadNgFonts();
    LocaleSettings.setLocaleSync(AppLocale.en);
  });

  testWidgets('shows the options with the chosen one marked, direction as its caption', (tester) async {
    await _open(tester, selected: _options[1], descending: true, cleared: [], golden: true);
    expect(find.text('Sort by'), findsOneWidget);
    expect(find.text('Descending'), findsOneWidget);
    expect(find.text('Clear'), findsOneWidget);
    await expectCanvas('dlg-05-sort-panel-1200');
  });

  testWidgets('OK picks with the default direction, OK on the chosen row flips it', (tester) async {
    final log = <(String, bool)>[];
    await _open(tester, log: log);
    await tester.tap(find.text('Year'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(log.last, ('year', true));
    expect(find.text('Descending'), findsOneWidget);
    await tester.tap(find.text('Year'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(log.last, ('year', false));
    expect(find.text('Ascending'), findsOneWidget);
    await tester.tap(find.text('Title'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(log.last, ('titleSort', false));
  });

  testWidgets('Clear reports and closes', (tester) async {
    final cleared = <String>[];
    await _open(tester, selected: _options[0], cleared: cleared);
    await tester.tap(find.text('Clear'));
    await tester.pumpAndSettle();
    expect(cleared, ['clear']);
    expect(find.text('Sort by'), findsNothing);
  });

  testWidgets('Back closes', (tester) async {
    await _open(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Sort by'), findsNothing);
  });
}
