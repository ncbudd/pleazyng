import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/ng/tv/detail/ng_detail_states.dart';
import 'package:plezy/ng/tv/onboarding/ng_onb_page.dart';

import '../kit/kit_board.dart' show loadNgFonts;
import 's3c_board.dart';

const _poster = 'art:kit-avatar-2009-backdrop.jpg';

Future<void> _pump(WidgetTester tester, Widget page, {Size canvas = boardCanvas, bool golden = false}) async {
  NgClock.debugNow = () => DateTime(2026, 12, 10, 20, 59);
  addTearDown(() => NgClock.debugNow = null);
  await BoardArt.prepare(tester, [_poster], frosts: [_poster]);
  await pumpCanvas(tester, page, canvas: canvas, golden: golden);
  await tester.pump();
  await settleArt(tester);
}

void main() {
  setUpAll(() async {
    LocaleSettings.setLocaleSync(AppLocale.en);
    await loadNgFonts();
  });

  group('detail state goldens (S3 st-11, st-12)', () {
    testWidgets('loading', (tester) async {
      await _pump(
        tester,
        const NgDetailLoading(title: 'Avatar', year: 2009, posterPath: _poster, serverId: 's1', serverName: 'Tower'),
        golden: true,
      );
      await expectCanvas('s3c-detail-loading');
    });

    testWidgets('gone', (tester) async {
      await _pump(
        tester,
        NgDetailGone(
          title: 'Avatar',
          year: 2009,
          posterPath: _poster,
          serverId: 's1',
          serverName: 'Tower',
          onBack: () {},
          onLookFor: () {},
          onRequest: () {},
        ),
        golden: true,
      );
      await expectCanvas('s3c-detail-gone');
    });
  });

  group('detail state behaviour', () {
    testWidgets('gone says which server and focuses Go back; pills without a callback are not drawn', (tester) async {
      var back = 0;
      await _pump(tester, NgDetailGone(title: 'Avatar', serverId: 's1', serverName: 'Tower', onBack: () => back++));
      expect(find.textContaining('Tower'), findsOneWidget);
      expect(find.text('Go back'), findsOneWidget);
      expect(find.text('Look for it'), findsNothing);
      expect(find.text('Request it'), findsNothing);
      expect(back, 0);
    });

    testWidgets('loading shows the title at once', (tester) async {
      await _pump(tester, const NgDetailLoading(title: 'Avatar', year: 2009));
      expect(find.textContaining('Avatar'), findsWidgets);
      expect(find.textContaining('Getting the details'), findsOneWidget);
    });
  });
}
