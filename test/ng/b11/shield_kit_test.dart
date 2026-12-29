import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:plezy/widgets/media_scroll_behavior.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/ng/tv/detail/ng_detail_title.dart';
import 'package:plezy/ng/tv/kit/ng_row_hold.dart';
import 'package:plezy/ng/tv/kit/ng_rows.dart';

import 'package:plezy/ng/core/home/home_row.dart';
import 'package:plezy/ng/tv/focus/ng_focus_key.dart';
import 'package:plezy/ng/tv/home/ng_hero_band.dart';
import 'package:plezy/ng/tv/home/ng_home_cards.dart';
import 'package:plezy/ng/tv/theme/ng_tokens.dart';

import '../../test_helpers/media_items.dart';
import '../harness/ng_tv_harness.dart';

final _root = NgFocusKey('shield-test');
NgFocusKey _row(int r) => _root.child('row:$r');
NgFocusKey _item(int r, int i) => _row(r).child('item:$i');

/// Nick's Shield notes of 12-12: the delay slider on its white row (4), Right and Left at a row's end (10), the title
/// that is never text first (2).
void main() {
  group('4: the delay slider on the white focus row', () {
    testWidgets('value text, arrows and slider are ink on the focused row, light on a resting one', (tester) async {
      await pumpNgTv(
        tester,
        Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 520,
              child: Column(
                children: [
                  NgSliderRow(
                    label: 'Delay',
                    autofocus: true,
                    directKeys: true,
                    index: 5,
                    count: 11,
                    onChanged: (_) {},
                    valueLabel: (i) => '+${i * 50}',
                  ),
                  NgSliderRow(label: 'Other', index: 2, count: 11, onChanged: (_) {}, valueLabel: (i) => '$i ms'),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final focused = tester.widget<Text>(find.text('+250'));
      expect(focused.style!.color!.computeLuminance(), lessThan(.1), reason: 'ink on the white row');
      final resting = tester.widget<Text>(find.text('2 ms'));
      expect(resting.style!.color!.computeLuminance(), greaterThan(.3), reason: 'light on a resting row');
      // The knob of the focused row's slider is ink too.
      final knobs = tester
          .widgetList<Container>(find.descendant(of: find.byType(NgSliderView).first, matching: find.byType(Container)))
          .map((c) => c.decoration)
          .whereType<ShapeDecoration>()
          .toList();
      expect(knobs, isNotEmpty);
      expect(knobs.last.color!.computeLuminance(), lessThan(.1));
    });
  });

  group('10: NgRowHold', () {
    Widget grid(List<FocusNode> a, List<FocusNode> b) => MaterialApp(
      home: Material(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            NgRowHold(
              child: Row(
                children: [for (final n in a) Focus(focusNode: n, child: const SizedBox(width: 60, height: 40))],
              ),
            ),
            const SizedBox(height: 20),
            NgRowHold(
              child: Row(
                children: [for (final n in b) Focus(focusNode: n, child: const SizedBox(width: 60, height: 40))],
              ),
            ),
          ],
        ),
      ),
    );

    testWidgets('Right at the end of a row and Left at its start do nothing; inside a row they move', (tester) async {
      final a = [for (var i = 0; i < 3; i++) FocusNode(debugLabel: 'a$i')];
      final b = [for (var i = 0; i < 3; i++) FocusNode(debugLabel: 'b$i')];
      addTearDown(() {
        for (final n in [...a, ...b]) {
          n.dispose();
        }
      });
      await tester.pumpWidget(grid(a, b));
      a[1].requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(FocusManager.instance.primaryFocus, a[2]);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(FocusManager.instance.primaryFocus, a[2], reason: 'the end holds; it never drops to the row below');
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();
      expect(FocusManager.instance.primaryFocus, a[0]);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();
      expect(FocusManager.instance.primaryFocus, a[0]);
      // Down still moves between the rows.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(FocusManager.instance.primaryFocus, b[0]);
    });
  });

  group('11: the focused row rests in one place, the last rows included', () {
    testWidgets('Home wheel reveals the last row dates and loads more without focusing a poster', (tester) async {
      final items = [
        for (var i = 0; i < 15; i++) testMediaItem(id: 'm$i', kind: MediaKind.movie, title: 'Movie $i', year: 2000 + i),
      ];
      var loads = 0;
      await pumpNgTv(
        tester,
        ScrollConfiguration(
          behavior: const MediaScrollBehavior(),
          child: NgBandRows(
            rows: [
              for (final id in ['a', 'b'])
                NgBandRow(id: id, title: 'Row $id', shape: HomeCardShape.poster, showCaptions: true, items: items),
            ],
            left: 120,
            rowsTop: 220,
            rowKey: _row,
            itemKey: _item,
            onKey: (r, i, key) => false,
            onNearEnd: () => loads++,
            cardBuilder: (context, row, r, i, card) => NgHomeCard(
              item: row.items[i],
              shape: row.shape,
              size: card.size,
              captionAlways: true,
              focusKey: card.focusKey,
              onKey: card.onKey,
              onFocused: card.onFocused,
              artwork: const ColoredBox(color: Color(0xFF222222)),
            ),
          ),
        ),
      );
      final last = find.byKey(const ValueKey('ng-row-b'));
      Finder year(int y) => find.descendant(of: last, matching: find.textContaining('$y'));
      final point = tester.getTopLeft(last) + const Offset(185, 75);
      await tester.sendEventToBinding(PointerScrollEvent(position: point, scrollDelta: const Offset(0, 600)));
      await tester.pumpAndSettle();
      expect(loads, 1);
      expect(tester.getRect(year(2000)).bottom, lessThan(ngTvLogicalSize.height - 24));
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: tester.getCenter(last));
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: last, matching: find.byIcon(Symbols.chevron_right_rounded)));
      await tester.pumpAndSettle();
      expect(tester.getRect(year(2014)).right, lessThan(ngTvLogicalSize.width));
      await tester.tap(find.descendant(of: last, matching: find.byIcon(Symbols.chevron_left_rounded)));
      await tester.pumpAndSettle();
      expect(tester.getRect(year(2000)).left, greaterThan(0));
    });

    testWidgets('rows 1, 3 and the very last all put their title at the same y', (tester) async {
      final items = [for (var i = 0; i < 3; i++) testMediaItem(id: 'm$i', kind: MediaKind.movie, title: 'Movie $i')];
      await pumpNgTv(
        tester,
        Material(
          color: NgTokens.tv.base,
          child: NgBandRows(
            rows: [
              for (final id in ['a', 'b', 'c', 'd', 'e', 'f', 'g'])
                NgBandRow(id: id, title: 'Row $id', shape: HomeCardShape.poster, items: items),
            ],
            left: 120,
            rowsTop: 200,
            rowKey: _row,
            itemKey: _item,
            onKey: (r, i, key) => false,
            cardBuilder: (context, row, r, i, card) => NgHomeCard(
              item: row.items[i],
              shape: row.shape,
              size: card.size,
              focusKey: card.focusKey,
              onKey: card.onKey,
              onFocused: card.onFocused,
              artwork: const ColoredBox(color: Color(0xFF222222)),
            ),
          ),
        ),
      );
      ngTvController.focus(_item(0, 0));
      await tester.pump(const Duration(seconds: 1));
      final state = tester.state<NgBandRowsState>(find.byType(NgBandRows));
      final ys = <double>[];
      for (final (k, id) in [(1, 'b'), (3, 'd'), (6, 'g')]) {
        state.focusRow(k);
        await tester.pump();
        await tester.pump(const Duration(seconds: 2));
        ys.add(tester.getRect(find.text('Row $id')).top);
      }
      expect(ys[1], closeTo(ys[0], 1), reason: 'a middle row rests where the second does');
      expect(ys[2], closeTo(ys[0], 1), reason: 'the last row scrolls up to the same place');
    });
  });

  group('2: NgDetailTitle', () {
    final noLogo = testMediaItem(id: 't1', kind: MediaKind.movie, title: 'Arrival');

    testWidgets('no logo named and the metadata not in: nothing is drawn; once in, the text title fades in', (
      tester,
    ) async {
      Widget host(bool ready) => MaterialApp(
        home: NgDetailTitle(item: noLogo, ready: ready, text: const Text('Arrival'), box: const Size(375, 60)),
      );
      await tester.pumpWidget(host(false));
      expect(find.text('Arrival'), findsNothing, reason: 'not text first');
      expect(find.byKey(const ValueKey('ng-title-pending')), findsOneWidget);
      await tester.pumpWidget(host(true));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Arrival'), findsOneWidget);
      expect(find.byKey(const ValueKey('ng-title-pending')), findsNothing);
    });
  });
}
