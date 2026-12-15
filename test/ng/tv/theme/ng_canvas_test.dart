import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/ng/tv/theme/ng_canvas.dart';

void main() {
  testWidgets('live resolution and density changes keep the same TV composition', (tester) async {
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(640, 480);
    const target = ValueKey('target');
    await tester.pumpWidget(const NgCanvasScale(child: SizedBox.expand(key: target)));
    expect(tester.getSize(find.byKey(target)), const Size(1200, 900));
    tester.view.physicalSize = const Size(3840, 2160);
    tester.view.devicePixelRatio = 2;
    await tester.pump();
    expect(tester.getSize(find.byKey(target)), NgCanvas.size);
    expect(tester.getRect(find.byKey(target)).size, const Size(1920, 1080));
  });
  for (final (physical, density) in [
    (const Size(720, 480), 1.0),
    (const Size(1366, 768), 1.0),
    (const Size(7680, 4320), 2.0),
    (const Size(3840, 2160), 4.0),
    (const Size(3840, 2160), 1.0),
    (const Size(1920, 1080), 1.0),
    (const Size(1280, 720), 1.5),
    (const Size(2560, 1080), 1.0),
    (const Size(1024, 768), 1.0),
  ]) {
    testWidgets('TV layout fills $physical at $density with usable edge targets', (tester) async {
      tester.view.physicalSize = physical;
      tester.view.devicePixelRatio = density;
      addTearDown(tester.view.reset);
      final viewport = physical / density;
      bool tapped = false;
      late MediaQueryData query;
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: MediaQuery(
            data: MediaQueryData.fromView(tester.view).copyWith(padding: const EdgeInsets.all(16)),
            child: NgCanvasScale(
              child: Builder(
                builder: (context) {
                  query = MediaQuery.of(context);
                  return Align(
                    key: const ValueKey('canvas'),
                    alignment: Alignment.bottomRight,
                    child: GestureDetector(
                      onTap: () => tapped = true,
                      behavior: HitTestBehavior.opaque,
                      child: const SizedBox.square(dimension: 40),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );
      final rect = tester.getRect(find.byKey(const ValueKey('canvas')));
      expect(rect.topLeft.distance, lessThan(.01));
      expect((rect.bottomRight - viewport.bottomRight(Offset.zero)).distance, lessThan(.01));
      expect(query.size.width, greaterThanOrEqualTo(NgCanvas.size.width - .01));
      expect(query.size.height, greaterThanOrEqualTo(NgCanvas.size.height - .01));
      if (physical.aspectRatio == NgCanvas.size.aspectRatio) {
        expect(query.size.width, closeTo(1200, .01));
        expect(query.size.height, closeTo(675, .01));
      }
      expect(query.size.width * query.devicePixelRatio, closeTo(physical.width, .01));
      expect(query.padding.left * query.devicePixelRatio, closeTo(16 * density, .01));
      await tester.tapAt(rect.bottomRight - const Offset(5, 5));
      expect(tapped, isTrue);
    });
  }
}
