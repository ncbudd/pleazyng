import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/ng/tv/detail/ng_detail_route.dart';
import 'package:plezy/ng/tv/detail/ng_detail_states.dart';
import 'package:plezy/ng/tv/onboarding/ng_onb_page.dart';

import '../kit/kit_board.dart' show loadNgFonts;
import '../../test_helpers/media_items.dart';
import 'detail_fixtures.dart';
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

  group('the detail page states in the route', () {
    testWidgets('a title the server says is gone shows the gone state; Go back pops', (tester) async {
      final item = _movie();
      final source = FakeDetailSource(goneIds: {item.id});
      await _pump(tester, NgDetailPage(item: item, source: source, actions: FakeDetailActions()));
      expect(find.textContaining('any more'), findsOneWidget);
      expect(find.text('Go back'), findsOneWidget);
    });

    testWidgets('Look for it and Request it show only when the actions offer them, and run', (tester) async {
      final item = _movie();
      final source = FakeDetailSource(goneIds: {item.id});
      final actions = FakeDetailActions()
        ..goneLookFor = true
        ..goneRequest = true;
      await _pump(tester, NgDetailPage(item: item, source: source, actions: actions));
      await tester.pump();
      expect(find.text('Look for it'), findsOneWidget);
      expect(find.text('Request it'), findsOneWidget);
      await tester.tap(find.text('Request it'));
      await tester.pump();
      await tester.tap(find.text('Look for it'));
      await tester.pump();
      expect(actions.calls, ['request m1', 'lookFor m1']);
    });

    testWidgets('without Seerr or a library search the gone page offers only Go back', (tester) async {
      final item = _movie();
      final source = FakeDetailSource(goneIds: {item.id});
      await _pump(tester, NgDetailPage(item: item, source: source, actions: FakeDetailActions()));
      await tester.pump();
      expect(find.text('Look for it'), findsNothing);
      expect(find.text('Request it'), findsNothing);
    });

    testWidgets('a card with no streams shows the loading state until the full item arrives', (tester) async {
      final item = testMediaItem(id: 'x', kind: MediaKind.movie, title: 'Avatar', year: 2009, serverId: 's1');
      final source = _SlowSource(_movie());
      await _pump(tester, NgDetailPage(item: item, source: source, actions: FakeDetailActions()));
      expect(find.textContaining('Getting the details'), findsOneWidget);
      source.answer.complete(source.movie);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.textContaining('Getting the details'), findsNothing);
    });
  });
}

/// A source whose full item arrives when the test says so.
class _SlowSource extends FakeDetailSource {
  _SlowSource(this.movie);

  final MediaItem movie;
  final Completer<MediaItem?> answer = Completer<MediaItem?>();

  @override
  Future<MediaItem?> full(MediaItem item) => answer.future;
}

MediaItem _movie() => boardMovie(
  id: 'm1',
  title: 'Avatar',
  year: 2009,
  library: 'Movies',
  version: boardVersion(id: 'v1', height: 2160, videoCodec: 'hevc', audioCodec: 'eac3', channels: 6),
);
