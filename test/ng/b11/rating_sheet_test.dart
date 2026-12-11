import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/navigation/tv_screen_hooks.dart';
import 'package:plezy/ng/tv/detail/ng_rating_sheet.dart';
import 'package:plezy/ng/tv/theme/ng_tokens.dart';

import '../kit/kit_board.dart' show loadNgFonts;
import '../s3c/s3c_board.dart';

/// The rating sheet as an NG sheet over his state (kit-12 value dialogs).

TvRatingRequest _request(List<String> log, {bool favoriteOnly = false, int units = 7, bool noTrackers = false}) =>
    TvRatingRequest(
      title: 'Rate',
      emptyNote: 'No connected services',
      rows: [
        TvRatingRow(
          id: 'server',
          title: 'Server',
          subtitle: 'Plex - Home',
          units: favoriteOnly ? null : units,
          favorite: favoriteOnly ? true : null,
          status: 'Saved',
          onDecrease: () => log.add('down'),
          onIncrease: () => log.add('up'),
          onSubmit: () => log.add('save'),
        ),
        if (!noTrackers)
          TvRatingRow(
            id: 'trakt',
            title: 'Trakt',
            subtitle: 'Connected as sam',
            units: 0,
            status: 'Not available',
            statusError: true,
            onDecrease: () => log.add('t-down'),
            onIncrease: () => log.add('t-up'),
            onSubmit: () => log.add('t-save'),
          ),
      ],
    );

void main() {
  setUpAll(() async {
    await loadNgFonts();
    LocaleSettings.setLocaleSync(AppLocale.en);
  });

  testWidgets('rows with stars; Left and Right step, OK saves, an error shows on the row; golden', (tester) async {
    final log = <String>[];
    await pumpCanvas(
      tester,
      ColoredBox(
        color: NgTokens.tv.base,
        child: NgRatingSheet(request: _request(log)),
      ),
      canvas: tvCanvas,
      golden: true,
    );
    expect(find.text('Server'), findsOneWidget);
    expect(find.text('Trakt'), findsOneWidget);
    expect(find.text('Not available'), findsOneWidget);
    await expectCanvas('kit-12-rating-sheet-1200');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect(log, ['up', 'down', 'save']);
  });

  testWidgets('a server without stars shows the favourite; no trackers shows the note', (tester) async {
    final log = <String>[];
    await pumpCanvas(
      tester,
      NgRatingSheet(request: _request(log, favoriteOnly: true, noTrackers: true)),
      canvas: tvCanvas,
    );
    expect(find.text(t.rateSheet.favorited), findsOneWidget);
    expect(find.text('No connected services'), findsOneWidget);
  });
}
