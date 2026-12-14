import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/ng/core/home/home_row.dart';
import 'package:plezy/ng/tv/focus/ng_focus_key.dart';
import 'package:plezy/ng/tv/home/ng_hero_band.dart';
import 'package:plezy/ng/tv/home/ng_home_cards.dart';
import 'package:plezy/ng/tv/theme/ng_tokens.dart';

import '../../test_helpers/media_items.dart';
import '../harness/ng_tv_harness.dart';

MediaItem _movie(String id) => testMediaItem(id: id, kind: MediaKind.movie, title: 'Movie $id', serverId: 'tower');

final _root = NgFocusKey('glow-test');
NgFocusKey _row(int r) => _root.child('row:$r');
NgFocusKey _item(int r, int i) => _row(r).child('item:$i');

void main() {
  testWidgets('no clip or mask layer between a focused card and the page cuts its glow into a box', (tester) async {
    await pumpNgTv(
      tester,
      Material(
        color: NgTokens.tv.base,
        child: NgBandRows(
          rows: [
            NgBandRow(
              id: 'a',
              title: 'First row',
              shape: HomeCardShape.poster,
              items: [_movie('1'), _movie('2'), _movie('3')],
            ),
            NgBandRow(id: 'b', title: 'Second row', shape: HomeCardShape.poster, items: [_movie('4')]),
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
    for (final (r, i) in [(0, 0), (0, 1), (1, 0)]) {
      ngTvController.focus(_item(r, i));
      await tester.pump(const Duration(milliseconds: 500));
      final card = find.descendant(
        of: find.byKey(ValueKey('ng-row-${r == 0 ? 'a' : 'b'}')),
        matching: find.byType(NgHomeCard),
      );
      final element = card.evaluate().elementAt(i);
      final box = element.renderObject! as RenderBox;
      final rect = box.localToGlobal(Offset.zero) & box.size;
      // The glow is visible to about 60 dp out (the widest shadow blurs 80, a gaussian).
      final need = rect.inflate(60);
      final room = NgGlowRoom.vertical;
      expect(room, greaterThanOrEqualTo(80));
      element.visitAncestorElements((ancestor) {
        final ro = ancestor.renderObject;
        if (ro is RenderClipRect && ro.clipper != null) {
          final clip = ro.clipper!.getClip(ro.size);
          final global = ro.localToGlobal(clip.topLeft) & clip.size;
          // Only the row's left and vertical sides matter here: the right is the screen edge.
          expect(global.left, lessThanOrEqualTo(need.left), reason: 'clip cuts the glow at the left');
          expect(global.top, lessThanOrEqualTo(need.top), reason: 'clip cuts the glow at the top');
          expect(global.bottom, greaterThanOrEqualTo(need.bottom), reason: 'clip cuts the glow at the bottom');
        }
        if (ro is RenderShaderMask) {
          final global = ro.localToGlobal(Offset.zero) & ro.size;
          expect(global.top, lessThanOrEqualTo(need.top), reason: 'mask layer cuts the glow at the top');
          expect(global.bottom, greaterThanOrEqualTo(need.bottom), reason: 'mask layer cuts the glow at the bottom');
        }
        return true;
      });
    }
  });
}
