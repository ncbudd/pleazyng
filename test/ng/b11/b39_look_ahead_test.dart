import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/ng/tv/kit/ng_look_ahead.dart';

import '../s3c/s3c_board.dart';

const double _w = 120, _gap = 12;

Widget _row(List<FocusNode> nodes, {bool lookAhead = true}) {
  final list = ListView.builder(
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.only(left: 20, right: 20),
    itemCount: nodes.length,
    itemBuilder: (_, i) => Padding(
      padding: const EdgeInsets.only(right: _gap),
      child: Focus(
        focusNode: nodes[i],
        child: SizedBox(key: ValueKey('card$i'), width: _w, height: 80),
      ),
    ),
  );
  return Scaffold(
    body: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(height: 100, child: lookAhead ? NgLookAhead(rightInset: 24, child: list) : list),
    ),
  );
}

void main() {
  testWidgets('a row scrolls so the focused card and one more card after it fit', (tester) async {
    final nodes = List.generate(14, (i) => FocusNode(debugLabel: 'c$i'));
    addTearDown(() {
      for (final n in nodes) {
        n.dispose();
      }
    });
    await pumpCanvas(tester, _row(nodes), canvas: tvCanvas);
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
      final next = tester.getRect(find.byKey(ValueKey('card${i + 1}')));
      expect(here.left, greaterThanOrEqualTo(board.left - .5), reason: 'card $i is not cut on the left');
      expect(
        next.right / 1,
        lessThanOrEqualTo(board.left + (1200 - 24) * scale + 1),
        reason: 'card ${i + 1} fits after card $i',
      );
    }
  });

  testWidgets('moving back left brings a card that started left of the edge back in view', (tester) async {
    final nodes = List.generate(14, (i) => FocusNode(debugLabel: 'c$i'));
    addTearDown(() {
      for (final n in nodes) {
        n.dispose();
      }
    });
    await pumpCanvas(tester, _row(nodes), canvas: tvCanvas);
    final board = tester.getRect(find.byKey(s3cBoardKey));
    nodes[10].requestFocus();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 600));
    nodes[3].requestFocus();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 600));
    expect(tester.getRect(find.byKey(const ValueKey('card3'))).left, greaterThanOrEqualTo(board.left - .5));
  });
}
