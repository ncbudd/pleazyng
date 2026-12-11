import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/ng/tv/debug/ng_preview.dart';

void main() {
  late Directory dir;
  late File file;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('ng_preview_test');
    file = File('${dir.path}/ng_preview')..writeAsStringSync('signin\n');
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('a fresh preview file is read', () {
    expect(readNgPreviewFile(file), 'signin');
  });

  test('a stale preview file is ignored, so an old check cannot flip a later launch to the sign-in page', () {
    final later = file.lastModifiedSync().add(ngPreviewFileMaxAge + const Duration(seconds: 1));
    expect(readNgPreviewFile(file, now: later), isNull);
  });

  test('a missing preview file is null', () {
    file.deleteSync();
    expect(readNgPreviewFile(file), isNull);
  });
}
