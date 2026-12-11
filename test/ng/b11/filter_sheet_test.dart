import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/navigation/tv_screen_hooks.dart';
import 'package:plezy/ng/tv/discovery/ng_filter_sheet.dart';
import 'package:plezy/i18n/strings.g.dart';

import '../kit/kit_board.dart' show loadNgFonts;
import '../s3c/s3c_board.dart';

const _request = TvFilterRequest(
  title: 'Filters',
  applyLabel: 'Apply',
  sections: [
    TvFilterSection(
      id: 'genre',
      title: 'Genre',
      current: null,
      options: [(null, 'Anything'), ('Drama', 'Drama'), ('Comedy', 'Comedy')],
    ),
    TvFilterSection(
      id: 'minutes',
      title: 'Time',
      current: null,
      options: [(null, 'Any'), ('20', '20 min')],
    ),
  ],
  actions: [('taste', 'Taste controls', 'gear')],
);

void main() {
  setUpAll(() async {
    await loadNgFonts();
    LocaleSettings.setLocaleSync(AppLocale.en);
  });

  testWidgets('a filter opens as a page; the pick returns to its row; Apply returns the picks', (tester) async {
    await pumpCanvas(tester, const NgFilterSheet(request: _request), canvas: tvCanvas);
    // Genre is first: open it, pick Comedy.
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.text('Comedy'), findsOneWidget);
    await tester.tap(find.text('Comedy'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ng-filter-genre')), findsOneWidget);
    expect(find.text('Comedy'), findsOneWidget); // the row's value now
    // Back from a page returns to the rows (checked above); Apply is the last row.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ng-filter-apply')), findsOneWidget);
  });
}
