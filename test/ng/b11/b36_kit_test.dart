import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/ng/tv/kit/ng_buttons.dart';
import 'package:plezy/ng/tv/kit/ng_rows.dart';

import '../harness/ng_tv_harness.dart';

/// B36 polish: a long Audio & subtitles value ends in an ellipsis inside the pill; a row's value on the white focus
/// row is drawn in ink.
void main() {
  testWidgets('a pill value past its cap ends in an ellipsis and the pill keeps its width', (tester) async {
    await pumpNgTv(
      tester,
      const Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: NgPill(
            label: 'Audio & subtitles',
            detail: 'English · Spanish · German · French · Italian · Off',
            detailMaxWidth: 150,
            onPressed: _noop,
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull, reason: 'no overflow stripe');
    final value = tester.widget<Text>(find.textContaining('English'));
    expect(value.overflow, TextOverflow.ellipsis);
    expect(tester.getSize(find.textContaining('English')).width, lessThanOrEqualTo(150));
  });

  testWidgets('a short pill value is not cut', (tester) async {
    await pumpNgTv(
      tester,
      const Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: NgPill(label: 'Audio & subtitles', detail: 'English · Off', detailMaxWidth: 150, onPressed: _noop),
        ),
      ),
    );
    final box = tester.getSize(find.text('English · Off'));
    final text = tester.renderObject<RenderBox>(find.text('English · Off'));
    expect(text.size.width, box.width);
    expect(box.width, lessThan(150));
  });

  testWidgets('a row value on the white focus row is ink, not light grey', (tester) async {
    await pumpNgTv(
      tester,
      Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 320,
            child: NgRow(
              label: 'Sort',
              autofocus: true,
              end: NgRowEnd.value('Audience Rating', chevron: false),
              onPressed: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final value = tester.widget<Text>(find.text('Audience Rating'));
    final color = value.style!.color!;
    expect(color.computeLuminance(), lessThan(0.05), reason: 'dark on the white row');
    expect(color.a, greaterThan(0.75), reason: 'and strong enough to read');
  });
}

void _noop() {}
