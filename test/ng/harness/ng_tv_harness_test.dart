import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/utils/platform_detector.dart';

import 'ng_tv_harness.dart';

void main() {
  testWidgets('harness configures 960x540 logical TV viewport and PlatformDetector.isTV', (tester) async {
    await pumpNgTv(tester, const SizedBox.expand(key: ValueKey('fullscreen')));

    final logicalSize = tester.view.physicalSize / tester.view.devicePixelRatio;
    expect(logicalSize, ngTvLogicalSize);
    expect(tester.getSize(find.byKey(const ValueKey('fullscreen'))), ngTvLogicalSize);
    expect(PlatformDetector.isTV(), isTrue);
  });
}
