require 'json'

# Compose with the Store profile; change only the macOS CocoaPods list.
def pleazyng_select_macos_plugins(macos_directory)
  root = File.expand_path('..', macos_directory)
  path = File.join(root, 'build', 'macos-native-plugins', 'profile.json')
  unless system('python3', File.join(root, 'scripts', 'apple', 'select_macos_plugins.py'),
                '--source-root', root, '--prepare', path)
    raise 'Could not prepare the scoped macOS native plugins'
  end
  profile = JSON.parse(File.read(path))
  return nil if profile.nil? # CodeQL's unresolved source-only checkout.

  original_plugin_list = method(:flutter_get_plugins_list)
  define_singleton_method(:flutter_get_plugins_list) do |dependencies_hash, platform|
    plugins = original_plugin_list.call(dependencies_hash, platform)
    next plugins unless platform == 'macos'

    plugins.reject { |plugin| profile['excluded_plugins'].include?(plugin['name']) }
  end
  profile
end

def pleazyng_record_macos_plugin_profile(installer, profile)
  return if profile.nil?

  File.write(File.join(installer.sandbox.root, 'pleazyng-native-plugins.json'),
             JSON.pretty_generate(profile) + "\n")
end
