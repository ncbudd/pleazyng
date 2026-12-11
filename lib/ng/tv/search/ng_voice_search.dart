import 'package:flutter/services.dart';

/// Voice search through Android's own speech recognition screen (RecognizerIntent, handled in
/// VoiceSearchChannel.kt): no extra library. Nothing is asked until the viewer presses Voice; the recognizer app
/// asks for the microphone itself. Elsewhere (and when the device has no recognizer) it is not available.
class NgVoiceSearch {
  const NgVoiceSearch();

  static const MethodChannel _channel = MethodChannel('com.plezy/voice_search');

  /// The one in use; tests replace it.
  static NgVoiceSearch instance = const NgVoiceSearch();

  /// Whether a speech recognizer is installed.
  Future<bool> isAvailable() async {
    try {
      return await _channel.invokeMethod<bool>('available') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Shows the recognizer and returns the phrase heard; null when cancelled, nothing was heard or it failed.
  Future<String?> listen() async {
    try {
      final text = await _channel.invokeMethod<String>('listen');
      final trimmed = text?.trim();
      return trimmed == null || trimmed.isEmpty ? null : trimmed;
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }
}
