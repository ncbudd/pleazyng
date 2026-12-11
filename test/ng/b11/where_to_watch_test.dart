import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/navigation/tv_screen_hooks.dart';
import 'package:plezy/ng/tv/detail/ng_where_to_watch.dart';

import '../kit/kit_board.dart' show loadNgFonts;
import '../s3c/s3c_board.dart';

/// Where to watch as an NG page over his state (det-08).

TvExternalAccessRequest _request({List<String>? log, bool loading = false}) => TvExternalAccessRequest(
  title: 'Example Movie',
  creator: '',
  query: '',
  onQuery: (q) => log?.add('q:$q'),
  country: 'US',
  countries: const ['US', 'GB'],
  savingCountry: false,
  onCountry: (c) => log?.add('c:$c'),
  loading: loading,
  groups: [
    TvAccessGroup(
      label: 'Watch on',
      note: 'Availability by Example',
      rows: [
        TvAccessRow(id: 'a', name: 'Alpha Stream', caption: 'Subscription · US', onOpen: () => log?.add('open:a')),
        const TvAccessRow(id: 'b', name: 'Beta Rent', caption: 'Rent · US · 3.99'),
      ],
    ),
    TvAccessGroup(
      label: 'Links',
      rows: [
        TvAccessRow(
          id: 'c',
          name: 'Gamma Store',
          caption: 'Open on Gamma Store',
          preferred: true,
          onOpen: () => log?.add('open:c'),
          onTogglePreferred: () => log?.add('fav:c'),
        ),
      ],
    ),
  ],
);

void main() {
  setUpAll(() async {
    await loadNgFonts();
    LocaleSettings.setLocaleSync(AppLocale.en);
  });

  testWidgets('lists the sources and sites; rows open, the country asks; golden', (tester) async {
    final log = <String>[];
    await pumpCanvas(
      tester,
      NgWhereToWatch(request: _request(log: log)),
      canvas: tvCanvas,
      golden: true,
    );
    for (final n in ['Alpha Stream', 'Beta Rent', 'Gamma Store', 'US']) {
      expect(find.text(n), findsWidgets, reason: n);
    }
    await expectCanvas('det-08-where-to-watch-1200');
    await tester.tap(find.text('Alpha Stream'));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.text('Beta Rent'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(log, ['open:a']);
  });

  testWidgets('a running lookup shows a loading row', (tester) async {
    await pumpCanvas(tester, NgWhereToWatch(request: _request(loading: true)), canvas: tvCanvas);
    expect(find.text('Loading...'), findsOneWidget);
  });
}
