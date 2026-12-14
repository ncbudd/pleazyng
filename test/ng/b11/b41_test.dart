import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/ng/tv/detail/ng_detail_route.dart';
import 'package:plezy/ng/tv/kit/ng_row_hold.dart';
import 'package:plezy/ng/tv/player/ng_player_osd.dart' show NgPlayerLayout;
import 'package:plezy/ng/tv/kit/ng_buttons.dart';

import '../kit/kit_board.dart' show loadNgFonts;
import '../s3c/detail_fixtures.dart';

import '../s3c/s3c_board.dart';

const double _w = 120, _gap = 12, _margin = 92;

void main() {
  setUpAll(() async {
    LocaleSettings.setLocaleSync(AppLocale.en);
    await loadNgFonts();
  });

  testWidgets('a clipped strip never cuts the focused card: it rests at the page margin at the latest', (tester) async {
    final nodes = List.generate(14, (i) => FocusNode(debugLabel: 'c$i'));
    addTearDown(() {
      for (final n in nodes) {
        n.dispose();
      }
    });
    final list = ListView.builder(
      scrollDirection: Axis.horizontal,
      clipBehavior: Clip.none,
      padding: const EdgeInsets.only(left: _margin, right: 48),
      itemCount: nodes.length,
      itemBuilder: (_, i) => Padding(
        padding: const EdgeInsets.only(right: _gap),
        child: Focus(
          focusNode: nodes[i],
          child: SizedBox(key: ValueKey('card$i'), width: _w, height: 80),
        ),
      ),
    );
    await pumpCanvas(
      tester,
      Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            height: 100,
            child: NgRowHold(clipLeft: _margin - 3, child: list),
          ),
        ),
      ),
      canvas: tvCanvas,
    );
    final board = tester.getRect(find.byKey(s3cBoardKey));
    final scale = board.width / 1200;
    nodes[0].requestFocus();
    await tester.pump();
    for (var i = 1; i < 12; i++) {
      nodes[i].requestFocus();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 600));
      final here = tester.getRect(find.byKey(ValueKey('card$i')));
      // The clip starts 8 dp left of the margin; the ring and the lift reach about 6 dp out of the card.
      expect(
        here.left - 6 * scale,
        greaterThanOrEqualTo(board.left + (_margin - 8) * scale - .5),
        reason: 'card $i with its ring is inside the clip',
      );
      expect(
        here.left,
        greaterThanOrEqualTo(board.left + _margin * scale - .5),
        reason: 'card $i rests at the margin or later',
      );
    }
    // And back: the card the focus returns to is not cut either.
    nodes[4].requestFocus();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 600));
    expect(
      tester.getRect(find.byKey(const ValueKey('card4'))).left,
      greaterThanOrEqualTo(board.left + _margin * scale - .5),
    );
  });

  testWidgets('the show page always stacks the Play tile above the pills (also with one copy)', (tester) async {
    final f = showBoard();
    await BoardArt.prepare(tester, [f.item.artPath, f.item.clearLogoPath], frosts: [f.item.artPath!]);
    await pumpCanvas(
      tester,
      NgDetailPage(item: f.item, source: f.source, actions: FakeDetailActions()),
      canvas: tvCanvas,
    );
    await tester.pump();
    await settleArt(tester);
    final play = tester.getRect(find.byType(NgPlayTile).first);
    final pill = tester.getRect(find.byType(NgPill).first);
    expect(pill.top, greaterThanOrEqualTo(play.bottom - 1), reason: 'the pills sit under the Play tile');
    expect(pill.left, closeTo(play.left, 2), reason: 'both rows start on the text edge');
  });

  test('the player controls sit on a dark glass (a bright picture cannot wash them out)', () {
    expect(NgPlayerLayout.glass.a, closeTo(.58, .01));
  });
}
