import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/ng/tv/theme/ng_canvas.dart';

void main() {
  testWidgets('the canvas lays out at 1200 x 675 on a 960 x 540 screen and fills it, scaled by 0.8', (tester) async {
    tester.view.physicalSize = const Size(3840, 2160);
    tester.view.devicePixelRatio = 4;
    addTearDown(tester.view.reset);
    Size? laidOut;
    Size? queried;
    double? ratio;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: NgCanvasScale(
          child: Builder(
            builder: (context) {
              queried = MediaQuery.sizeOf(context);
              ratio = MediaQuery.devicePixelRatioOf(context);
              return LayoutBuilder(
                builder: (context, constraints) {
                  laidOut = constraints.biggest;
                  return const SizedBox.expand(key: ValueKey('canvas'));
                },
              );
            },
          ),
        ),
      ),
    );
    expect(laidOut, NgCanvas.size);
    expect(queried, NgCanvas.size);
    expect(ratio, closeTo(3.2, 0.001));
    // On screen the canvas covers the whole 960 x 540 dp surface.
    final rect = tester.getRect(find.byKey(const ValueKey('canvas')));
    expect(rect.topLeft, Offset.zero);
    expect(rect.bottomRight.dx, closeTo(960, 0.01));
    expect(rect.bottomRight.dy, closeTo(540, 0.01));
  });
}
