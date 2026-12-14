import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/ng/tv/library/ng_library_view.dart';
import 'package:plezy/ng/tv/theme/ng_tokens.dart';
import 'package:plezy/services/settings_service.dart';

import '../kit/kit_board.dart' show loadNgFonts;
import '../s3c/s3c_board.dart';

class _Fake implements NgLibraryViewOptions {
  @override
  List<String> groupings = const ['shows', 'seasons', 'episodes', 'folders'];
  @override
  String grouping = 'shows';
  @override
  String get defaultGrouping => 'shows';
  @override
  ViewMode viewMode = ViewMode.grid;
  @override
  int density = 3;
  @override
  Future<void> setGrouping(String g) async => grouping = g;
  @override
  void setViewMode(ViewMode m) => viewMode = m;
  @override
  void setDensity(int d) => density = d;
}

void main() {
  setUpAll(() async {
    await loadNgFonts();
    LocaleSettings.setLocaleSync(AppLocale.en);
  });

  testWidgets('the View panel lists Group by, View mode and Card size with their current values; golden', (
    tester,
  ) async {
    await pumpCanvas(
      tester,
      ColoredBox(
        color: NgTokens.tv.base,
        child: NgLibraryViewPanel(options: _Fake(), onChanged: () {}),
      ),
      canvas: tvCanvas,
      golden: true,
    );
    expect(find.text('Group by'), findsOneWidget);
    expect(find.text('TV Shows'), findsOneWidget);
    expect(find.text('View mode'), findsOneWidget);
    expect(find.text('Grid'), findsOneWidget);
    expect(find.text('Card size'), findsOneWidget);
    await expectCanvas('lib-view-panel-1200');
  });

  testWidgets('choosing a grouping saves it and applies; the default grouping stays in NG', (tester) async {
    final o = _Fake();
    var applied = 0;
    await pumpCanvas(
      tester,
      NgLibraryViewPanel(options: o, onChanged: () => applied++),
      canvas: tvCanvas,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.text('Seasons'), findsOneWidget);
    await tester.tap(find.text('Seasons'));
    await tester.pumpAndSettle();
    expect(o.grouping, 'seasons');
    expect(applied, 1);
  });

  testWidgets('a choice opens as a page inside the panel and Back returns to the View rows', (tester) async {
    await pumpCanvas(
      tester,
      NgLibraryViewPanel(options: _Fake(), onChanged: () {}),
      canvas: tvCanvas,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ng-view-group')), findsNothing);
    expect(find.text('Seasons'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ng-view-group')), findsOneWidget);
  });

  testWidgets('after a choice, focus returns to the row the page was opened from', (tester) async {
    await pumpCanvas(
      tester,
      NgLibraryViewPanel(options: _Fake(), onChanged: () {}),
      canvas: tvCanvas,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    final row = find.byKey(const ValueKey('ng-view-mode'));
    expect(row, findsOneWidget);
    final focus = FocusManager.instance.primaryFocus!;
    expect(
      find.descendant(of: row, matching: find.byWidgetPredicate((w) => w is Focus && w.focusNode == focus)),
      findsWidgets,
    );
  });
}
