package com.edde746.plezy

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.speech.RecognizerIntent
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Voice search through Android's own speech recognition screen (RecognizerIntent); no extra library. The
 * recognizer app asks for the microphone itself, only when the viewer presses Voice. Calls:
 *  - `available`: whether a speech recognizer is installed.
 *  - `listen`: shows it and returns the best phrase, or null when cancelled or nothing was heard.
 */
internal class VoiceSearchChannel(private val activity: Activity) {
  companion object {
    private const val CHANNEL = "com.plezy/voice_search"
    const val REQUEST_CODE = 7462
  }

  private var pendingResult: MethodChannel.Result? = null

  fun attach(messenger: BinaryMessenger) {
    MethodChannel(messenger, CHANNEL).setMethodCallHandler(::onMethodCall)
  }

  private fun intent() =
    Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
      putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
      putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
    }

  private fun isAvailable(): Boolean = intent().resolveActivity(activity.packageManager) != null

  private fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
    when (call.method) {
      "available" -> result.success(isAvailable())
      "listen" -> {
        if (pendingResult != null) {
          result.error("BUSY", "Voice search is already listening", null)
          return
        }
        if (!isAvailable()) {
          result.success(null)
          return
        }
        pendingResult = result
        try {
          @Suppress("DEPRECATION")
          activity.startActivityForResult(intent(), REQUEST_CODE)
        } catch (e: ActivityNotFoundException) {
          pendingResult = null
          result.success(null)
        }
      }
      else -> result.notImplemented()
    }
  }

  fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
    if (requestCode != REQUEST_CODE) return false
    val result = pendingResult
    pendingResult = null
    val phrase =
      if (resultCode == Activity.RESULT_OK) {
        data?.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)?.firstOrNull()
      } else {
        null
      }
    result?.success(phrase)
    return true
  }

  fun dispose() {
    pendingResult?.success(null)
    pendingResult = null
  }
}
