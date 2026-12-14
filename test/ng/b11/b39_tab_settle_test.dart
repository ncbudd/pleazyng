import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/ng/tv/kit/ng_buttons.dart';
import 'package:plezy/ng/tv/kit/ng_tab_settle.dart';

import '../s3c/s3c_board.dart';

/// Every NG tab bar follows focus after the same 250 ms pause (usability a58).
void main() {
  test('the pause is 250 ms and is the default of the kit tab', () {
    expect(ngTabSettle, const Duration(milliseconds: 250));
    expect(const NgTab(label: 'x', chosen: false, onSelected: _noop).settle, ngTabSettle);
  });

  testWidgets('NgTabSettle selects only when focus stays for the pause', (tester) async {
    final settle = NgTabSettle();
    var focused = true;
    var picked = 0;
    settle.focused(stillFocused: () => focused, select: () => picked++);
    await tester.pump(const Duration(milliseconds: 200));
    expect(picked, 0);
    await tester.pump(const Duration(milliseconds: 100));
    expect(picked, 1);

    // Focus moved on before the pause ended: nothing.
    settle.focused(stillFocused: () => focused, select: () => picked++);
    focused = false;
    await tester.pump(const Duration(milliseconds: 400));
    expect(picked, 1);

    // A second tab focused inside the pause takes over from the first.
    focused = true;
    settle.focused(stillFocused: () => focused, select: () => picked += 10);
    await tester.pump(const Duration(milliseconds: 100));
    settle.focused(stillFocused: () => focused, select: () => picked += 100);
    await tester.pump(const Duration(milliseconds: 400));
    expect(picked, 101);
    settle.dispose();
  });

  testWidgets('a kit tab (Downloads, Live TV, music) selects after the pause without OK', (tester) async {
    final node = FocusNode();
    addTearDown(node.dispose);
    var selected = 0;
    await pumpCanvas(
      tester,
      Align(
        alignment: Alignment.topLeft,
        child: NgTab(label: 'Queue', chosen: false, focusNode: node, onSelected: () => selected++),
      ),
    );
    node.requestFocus();
    await tester.pump(const Duration(milliseconds: 200));
    expect(selected, 0);
    await tester.pump(const Duration(milliseconds: 100));
    expect(selected, 1);
  });
}

void _noop() {}
