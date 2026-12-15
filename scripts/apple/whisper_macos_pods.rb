require 'json'
require 'open3'

def pleazyng_configure_macos_whisper_exports(installer, macos_directory, native_profile)
  return if native_profile.nil? # Source-only CodeQL checkout has no native build.

  root = File.expand_path('..', macos_directory)
  script = File.join(root, 'scripts/apple/whisper_macos_exports.py')
  stdout, stderr, status = Open3.capture3('python3', script, '--source-root', root, '--prepare')
  raise "Could not verify pinned macOS Whisper sources: #{stderr}" unless status.success?

  package = JSON.parse(stdout).fetch('package_root')
  targets = installer.pods_project.targets.select { |target| target.name == 'flutter_whisper_ggml' }
  raise 'Expected one source-built macOS Whisper pod target' unless targets.length == 1

  target = targets.first
  release = target.build_configurations.select { |config| config.name == 'Release' }
  raise 'Expected one Release configuration for macOS Whisper' unless release.length == 1

  export_file = File.join(root, 'scripts/apple/Whisper.exports')
  release.first.build_settings['EXPORTED_SYMBOLS_FILE[sdk=macosx*]'] = export_file
  release.first.build_settings['DEAD_CODE_STRIPPING[sdk=macosx*]'] = 'YES'

  name = 'Verify complete macOS Whisper bridge'
  phase = target.shell_script_build_phases.find { |candidate| candidate.name == name }
  phase ||= target.new_shell_script_build_phase(name)
  phase.shell_path = '/bin/bash'
  phase.always_out_of_date = '1'
  phase.input_paths = [
    '$(TARGET_BUILD_DIR)/$(EXECUTABLE_PATH)',
    File.join(root, '.dart_tool/package_config.json'), File.join(root, 'pubspec.lock'), export_file,
    *%w[whisper_macos_exports.py whisper_ios_exports.py whisper-macos-exports.lock.json
        whisper-ios-exports.lock.json macho_size.py].map { |path| File.join(root, 'scripts/apple', path) },
    File.join(root, 'tools/dv-engine/apple_runtime_abi.py'),
    *%w[lib macos/Runner ios/Runner shared/apple native].map { |path| File.join(root, path) },
    *%w[macos lib whisper/v1.9.2 windows pubspec.yaml LICENSE].map { |path| File.join(package, path) }
  ]
  phase.output_paths = ['$(DERIVED_FILE_DIR)/pleazyng-macos-whisper-exports.json']
  phase.shell_script = <<~'SH'
    set -euo pipefail
    case "${CONFIGURATION}:${PLATFORM_NAME}" in
      Release:macosx) ;;
      *) exit 0 ;;
    esac
    export PYTHONDONTWRITEBYTECODE=1
    python3 "${PODS_ROOT}/../../scripts/apple/whisper_macos_exports.py" \
      --source-root "${PODS_ROOT}/../.." --xcode-verify \
      --report "${DERIVED_FILE_DIR}/pleazyng-macos-whisper-exports.json"
  SH
end
