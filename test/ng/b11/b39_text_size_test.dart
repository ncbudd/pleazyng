import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/ng/tv/kit/ng_headers.dart';
import 'package:plezy/ng/tv/kit/ng_rows.dart';

import '../kit/kit_board.dart' show loadNgFonts;
import '../s3c/s3c_board.dart';

/// Usability a58 item 13: only the listed too-small texts grew, by about 15%; nothing else was touched.

double _size(WidgetTester tester, String text) => tester.widget<Text>(find.text(text)).style!.fontSize!;

void main() {
  setUpAll(loadNgFonts);

  testWidgets('sheet section labels are 15% larger', (tester) async {
    await pumpCanvas(
      tester,
      const Scaffold(body: Center(child: NgGroupLabel('Fine-tune'))),
      canvas: tvCanvas,
    );
    expect(_size(tester, 'Fine-tune'), closeTo(8.4 * 1.15, .1));
  });

  testWidgets('Settings rows and their values grow 15%; a row outside Settings does not', (tester) async {
    Widget row() => NgRowView(label: 'Row label', caption: 'A caption', end: NgRowEnd.value('Value', chevron: false));
    await pumpCanvas(
      tester,
      Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: 400, child: row()),
        ),
      ),
      canvas: tvCanvas,
    );
    final plain = (
      label: _size(tester, 'Row label'),
      caption: _size(tester, 'A caption'),
      value: _size(tester, 'Value'),
    );
    final plainHeight = tester.getSize(find.byType(NgRowView)).height;
    expect(plain.label, 12.5);

    await pumpCanvas(
      tester,
      Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: 400, child: NgRowBoost(child: row())),
        ),
      ),
      canvas: tvCanvas,
    );
    expect(_size(tester, 'Row label'), closeTo(plain.label * 1.15, .1));
    expect(_size(tester, 'A caption'), closeTo(plain.caption * 1.15, .1));
    expect(_size(tester, 'Value'), closeTo(plain.value * 1.15, .1));
    expect(
      tester.getSize(find.byType(NgRowView)).height,
      greaterThan(plainHeight),
      reason: 'the row grows with its text',
    );
  });
}
