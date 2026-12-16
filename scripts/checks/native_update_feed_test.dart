import 'dart:ffi';

import 'package:plezy/utils/native_update_feed.dart';

void main() {
  for (final entry in {
    Abi.macosArm64: 'appcast-macos-arm64.xml',
    Abi.macosX64: 'appcast-macos-x86_64.xml',
    Abi.linuxX64: 'appcast.xml',
  }.entries) {
    final url = nativeUpdateFeed(isMacOS: true, abi: entry.key);
    if (!url.endsWith('/${entry.value}')) throw StateError('Wrong update ABI: $url');
  }
  if (!nativeUpdateFeed(isMacOS: false, abi: Abi.windowsArm64).endsWith('/appcast.xml')) {
    throw StateError('Windows feed must remain universal');
  }
}
