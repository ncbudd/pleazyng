// SPDX-License-Identifier: GPL-3.0-or-later
package com.edde746.plezy.exoplayer

import android.graphics.ImageFormat
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaCodecList
import android.media.MediaFormat
import android.os.Build
import androidx.media3.common.C
import androidx.media3.common.Format
import java.nio.ByteBuffer

/** Optional low-priority hardware measurement decoder. The player's
 * presentation codec keeps the original compressed frames and their PTS.
 * Never assume that a Surface-only decoder can expose 10-bit images. */
internal class P010Decoder private constructor(
  private val codec: MediaCodec,
  private val width: Int,
  private val height: Int
) : HdrAnalysisDecoder.Auxiliary {
  companion object {
    private const val MIN_DECODERS = 2
    private const val MAX_WIDTH = 4096
    private const val MAX_HEIGHT = 2304
    private const val PLANE_COUNT = 3
    private const val UV_STEP = 4
    private const val IO_WAIT_US = 8_000L
    private const val DRAIN_WAIT_US = 25_000L
    private const val MIME = MediaFormat.MIMETYPE_VIDEO_HEVC

    fun open(source: Format, init: ByteArray): P010Decoder? {
      val pq = source.colorInfo?.colorTransfer == C.COLOR_TRANSFER_ST2084 &&
        source.colorInfo?.colorSpace == C.COLOR_SPACE_BT2020 &&
        source.colorInfo?.colorRange == C.COLOR_RANGE_LIMITED
      val size = source.width in 2..MAX_WIDTH && source.height in 2..MAX_HEIGHT
      val compatible = size && pq && source.drmInitData == null
      if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU || !compatible) return null
      var allocated: MediaCodec? = null
      return runCatching {
        val request = MediaFormat.createVideoFormat(MIME, source.width, source.height).apply {
          setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatYUVP010)
          setInteger(MediaFormat.KEY_PROFILE, MediaCodecInfo.CodecProfileLevel.HEVCProfileMain10)
          setInteger(MediaFormat.KEY_PRIORITY, 1)
          if (source.frameRate > 0) setFloat(MediaFormat.KEY_FRAME_RATE, source.frameRate)
        }
        val chosen = select(request) ?: return@runCatching null
        request.setByteBuffer("csd-0", ByteBuffer.wrap(init))
        val decoder = MediaCodec.createByCodecName(chosen)
        allocated = decoder
        decoder.configure(request, null, null, 0)
        decoder.start()
        P010Decoder(decoder, source.width, source.height)
      }.getOrElse {
        runCatching { allocated?.release() }
        null
      }
    }

    @android.annotation.TargetApi(Build.VERSION_CODES.TIRAMISU)
    private fun select(request: MediaFormat): String? =
      MediaCodecList(MediaCodecList.REGULAR_CODECS).codecInfos.firstOrNull { info ->
        !info.isEncoder && info.isHardwareAccelerated && !info.isAlias &&
          info.supportedTypes.any { it.equals(MIME, ignoreCase = true) } &&
          runCatching {
            val caps = info.getCapabilitiesForType(MIME)
            caps.maxSupportedInstances >= MIN_DECODERS &&
              MediaCodecInfo.CodecCapabilities.COLOR_FormatYUVP010 in caps.colorFormats &&
              caps.isFormatSupported(request)
          }.getOrDefault(false)
      }?.name
  }

  override var inputBlocked = false
    private set
  private var draining = false
  private var ended = false
  private val info = MediaCodec.BufferInfo()

  override fun submit(data: ByteArray?, id: Long): Boolean {
    inputBlocked = false
    return try {
      val index = codec.dequeueInputBuffer(IO_WAIT_US)
      if (index < 0) {
        inputBlocked = index == MediaCodec.INFO_TRY_AGAIN_LATER
        return false
      }
      val input = checkNotNull(codec.getInputBuffer(index))
      input.clear()
      if (data != null) input.put(data)
      draining = data == null
      codec.queueInputBuffer(index, 0, data?.size ?: 0, id, if (draining) MediaCodec.BUFFER_FLAG_END_OF_STREAM else 0)
      true
    } catch (_: RuntimeException) {
      false
    }
  }

  override fun poll(owner: HdrAnalysisDecoder): ByteArray? {
    if (ended) return ByteArray(0)
    return try {
      var slot = codec.dequeueOutputBuffer(info, if (draining) DRAIN_WAIT_US else 0)
      if (slot == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
        slot = codec.dequeueOutputBuffer(info, if (draining) DRAIN_WAIT_US else 0)
      }
      when {
        slot >= 0 -> read(owner, slot)
        slot == MediaCodec.INFO_TRY_AGAIN_LATER && !draining -> ByteArray(0)
        else -> null
      }
    } catch (_: RuntimeException) {
      null
    }
  }

  private fun read(owner: HdrAnalysisDecoder, slot: Int): ByteArray? = try {
    ended = info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0
    if (ended && info.size == 0) ByteArray(0) else measure(owner, slot)
  } finally {
    codec.releaseOutputBuffer(slot, false)
  }

  @android.annotation.TargetApi(Build.VERSION_CODES.TIRAMISU)
  private fun measure(owner: HdrAnalysisDecoder, slot: Int): ByteArray? {
    val output = codec.getOutputFormat(slot)
    if (output.getInteger(MediaFormat.KEY_COLOR_STANDARD) != MediaFormat.COLOR_STANDARD_BT2020 ||
      output.getInteger(MediaFormat.KEY_COLOR_TRANSFER) != MediaFormat.COLOR_TRANSFER_ST2084 ||
      output.getInteger(MediaFormat.KEY_COLOR_RANGE) != MediaFormat.COLOR_RANGE_LIMITED) return null
    return codec.getOutputImage(slot)?.use { image ->
      val crop = image.cropRect
      val planes = image.planes
      val bounds = crop.width() == width && crop.height() == height && crop.left == 0 && crop.top == 0
      val layout = planes.size == PLANE_COUNT && planes[0].pixelStride == 2 &&
        planes[1].pixelStride == UV_STEP && planes[2].pixelStride == UV_STEP
      if (image.format != ImageFormat.YCBCR_P010 || !bounds || !layout) return@use null
      val buffers = Array(PLANE_COUNT) { planes[it].buffer.slice() }
      owner.measureP010(info.presentationTimeUs, width, height, buffers, IntArray(PLANE_COUNT) { planes[it].rowStride })
    }
  }

  override fun release() {
    runCatching { codec.release() }
  }
}
