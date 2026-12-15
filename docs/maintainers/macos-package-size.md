# macOS package size and native speech profiles

The normal macOS build remains universal. Architecture-specific installers are
additional outputs made by selecting the exact ARM64 or Intel slice of every
Mach-O image before the normal signing and notarization stages. Fonts, models,
localizations, source archives, license notices and other resources remain in
each app. The thinning receipt measures ordinary file bytes, not download size
or an App Store processing estimate.

## Source-built speech runtime

`macos/Podfile` prepares `sherpa_onnx_macos` through
`scripts/apple/build_sherpa_macos.py`. The task-owned plugin replaces the
universal native library and adds one source/license notice bundle. The pub
cache, Flutter package metadata and other platforms' plugins are unchanged.

The shared Apple consumer profile is the pinned Moonshine/Silero configuration
in `sherpa-ios.lock.json`. The macOS lock additionally pins the actual published
Mac plugin, its 182 public C APIs, the exact Dart binding file, both
architectures and the macOS 14.0 application deployment floor. A new model,
provider or native consumer fails the build until its profile is reviewed.
Unused upstream APIs keep the shared profile's ABI-compatible unsupported
stubs; Dart's eager lookups still resolve. App source checks prevent new
consumers from reaching those stubs.

The ONNX Runtime source/dependency/operator configuration is shared with the
reviewed Apple runtime profile. `build_onnxruntime_macos.py` builds separate
static ARM64 and Intel archives and verifies each archive's Mach-O target.
The full runtime keeps CPU, CoreML and XNNPACK, ONNX and ORT model loading,
all tensor types, exceptions and RTTI. The Sherpa C API is then linked once for
each architecture and joined into the universal dylib. No model is downloaded
by the build scripts, and no new runtime download is introduced.

The exact pinned ORT source supports this build configuration:

- [`build_args.py`](https://github.com/microsoft/onnxruntime/blob/33ca9628233dc8f002435e868d4c2e9f82766ca1/tools/ci_build/build_args.py)
  accepts `--build_apple_framework`, `--macos MacOSX`, and `--use_xcode`.
  The latter selects the Xcode CMake generator.
- [`build.py`](https://github.com/microsoft/onnxruntime/blob/33ca9628233dc8f002435e868d4c2e9f82766ca1/tools/ci_build/build.py)
  requires Xcode for the MacOSX framework target and passes `macosx` as the
  SDK/sysroot when selected by this builder.
- [`onnxruntime.cmake`](https://github.com/microsoft/onnxruntime/blob/33ca9628233dc8f002435e868d4c2e9f82766ca1/cmake/onnxruntime.cmake)
  constructs `${CMAKE_CURRENT_BINARY_DIR}/${CMAKE_BUILD_TYPE}-${CMAKE_OSX_SYSROOT}/static_framework/onnxruntime.framework`.
  With the selected configuration, the output is
  `native/Release/Release-macosx/static_framework/onnxruntime.framework`.

Caches live under `build/macos-sherpa-native` and
`build/macos-onnxruntime-native`. Their identities include the source and
dependency pins, operator profile, build recipes, compiler, SDK and target
architecture. A completed cache is accepted only after its output hashes and
provider/platform contract pass again. UI-only consumer changes can reuse
the unchanged ONNX Runtime compilation while the enclosing consumer guard
still checks the new complete source file.

### Persisting the completed ONNX Runtime builds

Select Python 3.10+ and the actual build's Xcode/CMake toolchain before computing
the cache key. Use the combined key returned by the builder, which identifies
both architecture outputs; it is not itself an architecture directory name:

```sh
ORT_CACHE_KEY=$(python3 scripts/apple/build_onnxruntime_macos.py --root . --cache-key)
python3 scripts/apple/transfer_macos_onnxruntime_cache.py \
  --root . --cache-root "$GITHUB_WORKSPACE/.cache/pleazyng-macos-onnxruntime" \
  --key "$ORT_CACHE_KEY" --restore
# Run the normal Flutter/CocoaPods build here.
python3 scripts/apple/transfer_macos_onnxruntime_cache.py \
  --root . --cache-root "$GITHUB_WORKSPACE/.cache/pleazyng-macos-onnxruntime" \
  --key "$ORT_CACHE_KEY" --export
```

The persistent Actions cache path is
`.cache/pleazyng-macos-onnxruntime/<combined-key>`. It contains exactly the two
architecture identity directories, each with only `artifact/` and
`build-receipt.json`. The transfer helper checks the current source/operator/
toolchain identity, artifact hashes, Mach-O architecture, complete provider
contract and notices before and after copying. It never invokes a source build.
Native scratch, downloads, source trees and lock files are excluded. Links,
special files and unexpected output entries are rejected.

Run restore before the first native build in the fresh APFS build workspace.
The deliberate `root/build` link to that workspace is supported. Both outputs
are published together by renaming one fully verified directory. An existing
complete destination is verified and reused; a partial destination is left
unchanged and reported as an error. A missing persistent cache emits
`restored=false`. Export emits `verified=false` if either native build is
incomplete, and `verified=true` only after a complete persistent pair passes.
These single-line fields can be appended to `$GITHUB_OUTPUT`; save the Actions
cache only when `verified == 'true'`. Corrupt or incompatible caches fail the
step instead of being relabeled as a successful cache miss.

## Build and delivery checks

Before compiling, Xcode rechecks the selected prepared plugin, its receipt,
the current app consumer and the Dart binding source. The final app phase
checks the actual embedded runtime. It writes a bounded portable provenance
record at `Contents/Resources/pleazyng-sherpa-runtime.json` before the app is
sealed, and an external report at `build/symbols/macos/sherpa-runtime.json`.
Unstripped per-architecture libraries and their build receipt remain outside
the app under `build/symbols/macos/sherpa`.

Cold compilation or notarization recovery can verify the signed app without
the original native build cache or pub cache:

```sh
python3 scripts/apple/build_sherpa_macos.py \
  --root /path/to/frozen/source \
  --verify-bundle /path/to/Pleazyng.app \
  --architectures arm64 x86_64 \
  --report /path/outside/app/sherpa-universal.json
```

Use only `arm64` or `x86_64` for the corresponding thin app. This verification
reads the bundled build evidence, checks it against the frozen source/profile
pins and complete provider/C ABI contract, and compares the actual selected
runtime-section/UUID/export fingerprints. It does not rewrite a signed app.
`--xcode-bundle` is the build-time operation that requires the prepared cache
and creates the initial provenance.

Whisper uses the same complete 31-function Flutter bridge export boundary as
iOS, scoped to Release macOS source linking. The exact published macOS source
tree is pinned separately; CPU/Accelerate, model formats and bridge options
are retained on both architectures. The final verifier is likewise read-only:

```sh
python3 scripts/apple/whisper_macos_exports.py \
  --source-root /path/to/frozen/source \
  --verify-bundle /path/to/Pleazyng.app \
  --architectures arm64 x86_64 \
  --report /path/outside/app/whisper-universal.json
```

The thin-app stage preserves all build-input source and license receipts.
Apple DV provenance is projected onto the selected architecture only after
its runtime identity matches the corresponding original slice. LuaJIT's
embedded-library hash is refreshed after architecture selection and again
after final nested signing. These receipt updates happen before host sealing.

## Measurement and qualification boundary

The verified published Sherpa Mac 2.0.1 library was 58,000,608 bytes. Its Intel
slice was 30,887,168 bytes and its ARM64 slice 27,084,000 bytes; universal
container alignment accounts for the difference. These are baseline library
bytes, not a measured reduction in the completed DMG. The source builder
records the actual replacement size only when it runs on macOS.

Host tests cover both architecture contracts, complete C API preservation,
eager bindings, provider/type/error settings, altered cache detection,
source/model guard changes, thin-app identity and cold recovery without
mutation. Exact upstream build/parser/output-path sources were checked.
The macOS native compilation, actual CPU/CoreML inference, notarization and
finished installer measurements were not run in the Linux implementation
workspace. Build receipts explicitly keep runtime qualification separate from
binary and source verification; they must not be reported as a completed
inference or acceleration test.
