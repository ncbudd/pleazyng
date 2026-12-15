import 'dart:ffi';

/// Keep native Mac updates on the running ABI, including an Intel process under
/// Rosetta. Older clients retain the universal feed and can update safely.
String nativeUpdateFeed({required bool isMacOS, required Abi abi}) {
  const base = 'https://github.com/snapetech-org/pleazyng/releases/latest/download';
  if (isMacOS) {
    if (abi == Abi.macosArm64) return '$base/appcast-macos-arm64.xml';
    if (abi == Abi.macosX64) return '$base/appcast-macos-x86_64.xml';
  }
  return '$base/appcast.xml';
}
