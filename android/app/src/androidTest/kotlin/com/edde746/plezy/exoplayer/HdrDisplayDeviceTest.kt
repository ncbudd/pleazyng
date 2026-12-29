// SPDX-License-Identifier: GPL-3.0-or-later
package com.edde746.plezy.exoplayer

import android.app.Activity
import android.content.Intent
import android.media.MediaCodecInfo
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.view.Display
import android.view.Gravity
import android.view.SurfaceView
import android.widget.FrameLayout
import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.VideoSize
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.analytics.AnalyticsListener
import androidx.media3.exoplayer.mediacodec.MediaCodecSelector
import androidx.media3.exoplayer.source.ProgressiveMediaSource
import androidx.media3.extractor.ExtractorsFactory
import androidx.media3.extractor.mp4.Mp4Extractor
import androidx.media3.extractor.text.DefaultSubtitleParserFactory
import androidx.test.platform.app.InstrumentationRegistry
import com.edde746.plezy.libass.media.AssHandler
import java.io.File
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assume.assumeTrue
import org.junit.Test

/** Opt-in, debug APK only. See scripts/test_android_hdr_device.py.
 * Exercise the extractor and both codecs on a visible surface. The report
 * describes player evidence only. Verify the display independently. */
@OptIn(UnstableApi::class)
class HdrDisplayDeviceTest {
  private val instrumentation = InstrumentationRegistry.getInstrumentation()
  private val arguments = InstrumentationRegistry.getArguments()
  private val done = CountDownLatch(1)
  private val handler = Handler(Looper.getMainLooper())
  private val report = JSONObject()
  private var exo: ExoPlayer? = null

  @Volatile private var selected: DoviExtractorWrapper? = null
  private var decoder = ""
  private var stalls = 0
  private var start = 0L
  private var first = 0L
  private var failure: String? = null
  private var ended = false

  @Test fun qualify() {
    val name = arguments.getString("hdrFixture")
    assumeTrue("Requires an explicit local HDR fixture", name != null)
    require(name != null && Regex("dvtest-[a-f0-9]{16}[.](mp4|mkv)").matches(name))
    val context = instrumentation.targetContext
    val fixture = File(context.cacheDir, name)
    require(fixture.isFile)
    val route = checkNotNull(arguments.getString("hdrRoute"))
    val timeout = checkNotNull(arguments.getString("hdrTimeout")).toLong()
    val intent = Intent().setClassName(context, "com.edde746.plezy.mpv.MpvLifecycleTestActivity")
      .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
    val activity = instrumentation.startActivitySync(intent)
    try {
      instrumentation.runOnMainSync { open(activity, fixture, route) }
      val completed = done.await(timeout, TimeUnit.SECONDS)
      instrumentation.runOnMainSync { finishReport(activity, route, completed) }
      instrumentation.sendStatus(0, Bundle().apply { putString("hdrReport", report.toString()) })
      check(completed && ended && failure == null) { "Playback failed: $report" }
    } finally {
      instrumentation.runOnMainSync {
        handler.removeCallbacksAndMessages(null)
        exo?.release()
        activity.finish()
      }
    }
  }

  private val observeBuffer = object : Runnable {
    override fun run() {
      val player = exo ?: return
      selected?.selectedTrack(player.videoFormat?.id)?.analysisTiming?.update(
        player.totalBufferedDuration,
        player.playbackParameters.speed,
        player.isPlaying
      )
      if (done.count > 0) handler.postDelayed(this, 250L)
    }
  }

  private fun open(activity: Activity, file: File, route: String) {
    val surface = SurfaceView(activity)
    val frame = FrameLayout(activity)
    frame.addView(surface)
    activity.setContentView(frame)
    val mode = when (route) {
      "native" -> DvConversionMode.DISABLED
      "dv81" -> DvConversionMode.DV81
      "base", "plus" -> DvConversionMode.HEVC_STRIP
      else -> error("Unknown HDR path")
    }
    val renderers = DefaultRenderersFactory(activity).setEnableDecoderFallback(true)
    renderers.setMediaCodecSelector { mime, secure, tunnel ->
      val codecs = MediaCodecSelector.DEFAULT.getDecoderInfos(mime, secure, tunnel)
      if (MimeTypes.isVideo(mime)) {
        preferredVideoDecoders(codecs, true, route == "plus" && mime == MimeTypes.VIDEO_H265 && !secure)
      } else {
        codecs
      }
    }
    val player = ExoPlayer.Builder(activity, renderers).build()
    exo = player
    player.trackSelectionParameters = player.trackSelectionParameters.buildUpon()
      .setTrackTypeDisabled(C.TRACK_TYPE_AUDIO, true)
      .setTrackTypeDisabled(C.TRACK_TYPE_TEXT, true).build()
    player.setVideoSurfaceView(surface)
    player.addAnalyticsListener(object : AnalyticsListener {
      override fun onVideoDecoderInitialized(
        eventTime: AnalyticsListener.EventTime,
        decoderName: String,
        initializedTimestampMs: Long,
        initializationDurationMs: Long
      ) {
        decoder = decoderName
      }
    })
    player.addListener(object : Player.Listener {
      override fun onVideoSizeChanged(size: VideoSize) {
        if (size.width <= 0 || size.height <= 0) return
        frame.post {
          val factor = size.width * size.pixelWidthHeightRatio / size.height
          val w = minOf(frame.width, (frame.height * factor).toInt())
          if (w > 0) surface.layoutParams = FrameLayout.LayoutParams(w, (w / factor).toInt(), Gravity.CENTER)
        }
      }
      override fun onRenderedFirstFrame() {
        if (first == 0L) first = SystemClock.elapsedRealtime()
      }
      override fun onPlayerError(error: PlaybackException) {
        failure = error.errorCodeName
        done.countDown()
      }
      override fun onPlaybackStateChanged(state: Int) {
        if (first != 0L && state == Player.STATE_BUFFERING) stalls++
        if (state == Player.STATE_ENDED) {
          ended = true
          done.countDown()
        }
      }
    })
    val extractors = ExtractorsFactory {
      val subtitles = DefaultSubtitleParserFactory()
      val extractor = if (file.extension == "mkv") {
        ZlibMatroskaExtractor(subtitles, AssHandler())
      } else {
        Mp4Extractor(subtitles)
      }
      arrayOf(
        DoviExtractorWrapper(extractor, mode).apply {
          generateHdr10Plus = route == "plus"
          initialBufferMs = 1000
          onSelected = { selected = it }
        }
      )
    }
    val source = ProgressiveMediaSource.Factory(DefaultDataSource.Factory(activity), extractors)
      .createMediaSource(MediaItem.fromUri(Uri.fromFile(file)))
    start = SystemClock.elapsedRealtime()
    player.setMediaSource(source)
    player.prepare()
    player.play()
    handler.post(observeBuffer)
  }

  private fun selectedDecoderSupportsPlus(): Boolean {
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return false
    return runCatching {
      MediaCodecSelector.DEFAULT.getDecoderInfos(MimeTypes.VIDEO_H265, false, false).any { codec ->
        codec.name == decoder &&
          codec.profileLevels.any {
            it.profile == MediaCodecInfo.CodecProfileLevel.HEVCProfileMain10HDR10Plus
          }
      }
    }.getOrDefault(false)
  }

  @Suppress("DEPRECATION")
  private fun finishReport(activity: Activity, route: String, completed: Boolean) {
    val player = checkNotNull(exo)
    val format = player.videoFormat
    val track = selected?.selectedTrack(format?.id)
    val counters = player.videoDecoderCounters
    counters?.ensureUpdated()
    val display = activity.windowManager.defaultDisplay
    val types = display.hdrCapabilities?.supportedHdrTypes ?: intArrayOf()
    val supportsDv = format?.sampleMimeType == MimeTypes.VIDEO_DOLBY_VISION &&
      DoviBridge.selectedDecoderSupports(format, decoder)
    report.put("route", route).put("ended", completed && ended).put("error", failure)
      .put("decoder", decoder).put("decoderSupportsDv", supportsDv)
      .put("decoderSupportsPlus", selectedDecoderSupportsPlus())
      .put("displayTypes", JSONArray(types.toList()))
      .put("displayDv", Display.HdrCapabilities.HDR_TYPE_DOLBY_VISION in types)
      .put("mime", format?.sampleMimeType).put("codecs", format?.codecs)
      .put("transfer", format?.colorInfo?.colorTransfer).put("width", format?.width).put("height", format?.height)
      .put("sourceProfile", track?.sourceProfile ?: DvFormatRoute.profile(format?.codecs))
      .put("removedRpu", track?.strippedRpuNalCount).put("removedEl", track?.strippedElNalCount)
      .put("convertedRpu", track?.convertedRpuCount).put("rpuErrors", track?.rpuConversionFailureCount)
      .put("provider", track?.analysisProvider).put("generated", track?.generatedHdr10PlusFrames)
      .put("budgetTrips", track?.analysisOverruns).put("queued", counters?.queuedInputBufferCount)
      .put("rendered", counters?.renderedOutputBufferCount).put("dropped", counters?.droppedBufferCount)
      .put("stalls", stalls).put("firstFrameMs", if (first == 0L) -1 else first - start)
      .put("elapsedMs", SystemClock.elapsedRealtime() - start)
  }
}
