# Compose with the Store/native-plugin selectors while changing only macOS.
def pleazyng_use_prepared_macos_sherpa_plugin(path)
  return if path.empty? # Unresolved CodeQL source-only checkout.
  unless File.file?(File.join(path, 'macos', 'sherpa_onnx_macos.podspec'))
    raise 'The prepared macOS Sherpa plugin is missing its Podspec'
  end

  original_plugin_list = method(:flutter_get_plugins_list)
  define_singleton_method(:flutter_get_plugins_list) do |dependencies_hash, platform|
    plugins = original_plugin_list.call(dependencies_hash, platform)
    next plugins unless platform == 'macos'

    plugins.map do |plugin|
      plugin['name'] == 'sherpa_onnx_macos' ? plugin.merge('path' => path) : plugin
    end
  end
end
