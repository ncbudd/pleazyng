// SPDX-License-Identifier: GPL-3.0-or-later
package com.edde746.plezy.exoplayer

import android.graphics.ImageFormat
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaCodecList
import android.media.MediaFormat
import android.os.Build
import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.Format
import androidx.media3.common.util.UnstableApi
import java.nio.ByteBuffer

/** Optional low-priority hardware measurement decoder. The player's
 * presentation codec keeps the original compressed frames and their PTS.
 * Never assume that a Surface-only decoder can expose 10-bit images. */
@OptIn(UnstableApi::class)
internal class P010Decoder private constructor(
  private val codec: MediaCodec,
  private val width: Int,
  private val height: Int,
  override val replacement: (() -> HdrAnalysisDecoder.Auxiliary?)?
) : HdrAnalysisDecoder.Auxiliary {
  companion object {
    private const val MIN_DECODERS = 2
    private const val MAX_WIDTH = 4096
    private const val MAX_HEIGHT = 2304
    private const val PLANE_COUNT = 3
    private const val INTERLEAVED_PLANES = 2
    private const val UV_STEP = 4
    // Split the same 8 ms input wait across two attempts so an output
    // arriving during the first wait can be released before the second.
    private const val IO_WAIT_US = 4_000L
    private const val DRAIN_WAIT_US = 25_000L
    private const val MAX_OUTPUT_EVENTS = 4
    private const val NS_PER_US = 1000L
    private const val NO_OUTPUT_SLOT = Int.MIN_VALUE
    private const val MIME = MediaFormat.MIMETYPE_VIDEO_HEVC

    fun open(source: Format, init: ByteArray): P010Decoder? {
      // This factory is reached only for an identified PQ base. The
      // container can omit VUI fields, especially for Profile 7. Reject
      // contradictions here and require all three fields on decoder output.
      val color = source.colorInfo
      val pq = compatible(color?.colorTransfer, C.COLOR_TRANSFER_ST2084) &&
        compatible(color?.colorSpace, C.COLOR_SPACE_BT2020) &&
        compatible(color?.colorRange, C.COLOR_RANGE_LIMITED)
      val size = source.width in 2..MAX_WIDTH && source.height in 2..MAX_HEIGHT
      val compatible = size && pq && source.drmInitData == null
      if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU || !compatible) return null
      return runCatching {
        val request = MediaFormat.createVideoFormat(MIME, source.width, source.height).apply {
          setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatYUVP010)
          setInteger(MediaFormat.KEY_PROFILE, MediaCodecInfo.CodecProfileLevel.HEVCProfileMain10)
          setInteger(MediaFormat.KEY_PRIORITY, 1)
          if (source.frameRate > 0) setFloat(MediaFormat.KEY_FRAME_RATE, source.frameRate)
        }
        // Enumeration order need not match allocation availability. Release
        // each failed instance before trying the next compatible hardware codec.
        val names = candidates(request)
        names.withIndex().firstNotNullOfOrNull { (index, name) ->
          val next = if (index == names.lastIndex) null else {
            { names.drop(index + 1).firstNotNullOfOrNull { start(it, request, init, source, null) } }
          }
          start(name, request, init, source, next)
        }
      }.getOrNull()
    }

    private fun start(
      name: String,
      request: MediaFormat,
      init: ByteArray,
      source: Format,
      replacement: (() -> P010Decoder?)?
    ): P010Decoder? {
      val codec = runCatching { MediaCodec.createByCodecName(name) }.getOrNull() ?: return null
      return runCatching {
        // Preserve confirmed container colour tags if VUI is absent. Do
        // not manufacture missing tags. Output must still confirm all three.
        source.colorInfo?.let { color ->
          if (color.colorSpace == C.COLOR_SPACE_BT2020) {
            request.setInteger(MediaFormat.KEY_COLOR_STANDARD, MediaFormat.COLOR_STANDARD_BT2020)
          }
          if (color.colorTransfer == C.COLOR_TRANSFER_ST2084) {
            request.setInteger(MediaFormat.KEY_COLOR_TRANSFER, MediaFormat.COLOR_TRANSFER_ST2084)
          }
          if (color.colorRange == C.COLOR_RANGE_LIMITED) {
            request.setInteger(MediaFormat.KEY_COLOR_RANGE, MediaFormat.COLOR_RANGE_LIMITED)
          }
        }
        request.setByteBuffer("csd-0", ByteBuffer.wrap(init))
        codec.configure(request, null, null, 0)
        codec.start()
        P010Decoder(codec, source.width, source.height, replacement)
      }.getOrElse {
        runCatching { codec.release() }
        null
      }
    }

    private fun compatible(value: Int?, expected: Int) = value == null || value == Format.NO_VALUE || value == expected

    @androidx.annotation.RequiresApi(Build.VERSION_CODES.TIRAMISU)
    private fun candidates(request: MediaFormat): List<String> {
      return codecs().filter { info ->
        !info.isEncoder &&
          info.isHardwareAccelerated &&
          !info.isAlias &&
          info.supportedTypes.any { it.equals(MIME, ignoreCase = true) } &&
          runCatching {
            val caps = info.getCapabilitiesForType(MIME)
            caps.maxSupportedInstances >= MIN_DECODERS &&
              MediaCodecInfo.CodecCapabilities.COLOR_FormatYUVP010 in caps.colorFormats &&
              caps.isFormatSupported(request)
          }.getOrDefault(false)
      }.map { it.name }
    }

    private fun codecs() = MediaCodecList(MediaCodecList.REGULAR_CODECS).codecInfos
  }

  override var inputBlocked = false
    private set
  private var draining = false
  private var ended = false
  private val info = MediaCodec.BufferInfo()

  override fun submit(data: ByteArray?, id: Long): Boolean {
    // Drain already decoded images before blocking for an input slot.
    // The caller retries only packets the codec has not consumed.
    val waitUs = if (inputBlocked) IO_WAIT_US else 0L
    inputBlocked = false
    return try {
      val index = codec.dequeueInputBuffer(waitUs)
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

  @Suppress("DEPRECATION") // Synchronous codecs may still report INFO_OUTPUT_BUFFERS_CHANGED.
  private fun nextOutput(): Int {
    // A format change can post several control events. Keep the entire
    // wait for a picture bounded, including when draining at EOS.
    val deadline = if (draining) System.nanoTime() / NS_PER_US + DRAIN_WAIT_US else 0L
    repeat(MAX_OUTPUT_EVENTS) {
      val waitUs = if (draining) (deadline - System.nanoTime() / NS_PER_US).coerceAtLeast(0) else 0L
      val slot = codec.dequeueOutputBuffer(info, waitUs)
      if (slot != MediaCodec.INFO_OUTPUT_FORMAT_CHANGED && slot != MediaCodec.INFO_OUTPUT_BUFFERS_CHANGED) return slot
    }
    return NO_OUTPUT_SLOT
  }

  override fun poll(owner: HdrAnalysisDecoder): ByteArray? {
    if (ended) return ByteArray(0)
    return try {
      val slot = nextOutput()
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
    when {
      ended && info.size == 0 -> ByteArray(0)
      Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU -> measure(owner, slot)
      else -> null
    }
  } finally {
    codec.releaseOutputBuffer(slot, false)
  }

  @androidx.annotation.RequiresApi(Build.VERSION_CODES.TIRAMISU)
  private fun measure(owner: HdrAnalysisDecoder, slot: Int): ByteArray? {
    val output = codec.getOutputFormat(slot)
    if (output.getInteger(MediaFormat.KEY_COLOR_STANDARD) != MediaFormat.COLOR_STANDARD_BT2020 ||
      output.getInteger(MediaFormat.KEY_COLOR_TRANSFER) != MediaFormat.COLOR_TRANSFER_ST2084 ||
      output.getInteger(MediaFormat.KEY_COLOR_RANGE) != MediaFormat.COLOR_RANGE_LIMITED
    ) {
      return null
    }
    val picture = try {
      codec.getOutputImage(slot)
    } catch (_: UnsupportedOperationException) {
      null
    }
    // Do not reinterpret an invalid or vendor-specific Image as raw P010.
    return if (picture == null) {
      measureBuffer(owner, output, slot)
    } else {
      measureImage(owner, picture)
    }
  }

  @androidx.annotation.RequiresApi(Build.VERSION_CODES.TIRAMISU)
  private fun measureImage(owner: HdrAnalysisDecoder, picture: android.media.Image): ByteArray? =
    picture.use { image ->
      val crop = image.cropRect
      val planes = image.planes
      val bounds = crop.width() == width &&
        crop.height() == height &&
        crop.right <= image.width &&
        crop.bottom <= image.height
      if (image.format != ImageFormat.YCBCR_P010 || !bounds || !validLayout(planes)) return@use null
      val buffers = Array(planes.size) { planes[it].buffer }
      val strides = IntArray(planes.size) { planes[it].rowStride }
      val region = HdrAnalysisDecoder.Region(width, height, crop.left, crop.top)
      owner.measureP010(info.presentationTimeUs, region, buffers, strides)
    }

  @androidx.annotation.RequiresApi(Build.VERSION_CODES.TIRAMISU)
  private fun measureBuffer(owner: HdrAnalysisDecoder, output: MediaFormat, slot: Int): ByteArray? {
    val layout = LinearP010Output.describe(output, info, width, height) ?: return null
    val buffer = codec.getOutputBuffer(slot)
    return if (buffer != null && buffer.remaining() == info.size) {
      layout.storage.measure(owner, info.presentationTimeUs, layout.region, buffer)
    } else {
      null
    }
  }

  private fun validLayout(planes: Array<android.media.Image.Plane>) = planes.size in INTERLEAVED_PLANES..PLANE_COUNT &&
    planes[0].pixelStride == 2 &&
    planes[1].pixelStride == UV_STEP &&
    (planes.size == INTERLEAVED_PLANES || planes[2].pixelStride == UV_STEP)

  override fun release() {
    runCatching { codec.release() }
  }
}

/** MediaCodec raw output has inclusive crop endpoints. Require an unambiguous
 * buffer origin and explicit row geometry. A zero slice height can mean
 * either coded height or a vendor-specific alignment. */
@androidx.annotation.RequiresApi(Build.VERSION_CODES.TIRAMISU)
internal class LinearP010Output(
  val region: HdrAnalysisDecoder.Region,
  val storage: HdrAnalysisDecoder.LinearP010
) {
  companion object {
    fun describe(format: MediaFormat, info: MediaCodec.BufferInfo, width: Int, height: Int): LinearP010Output? {
      val color = format.getInteger(MediaFormat.KEY_COLOR_FORMAT, 0)
      val raw = color == MediaCodecInfo.CodecCapabilities.COLOR_FormatYUVP010
      val origin = info.offset == 0 && info.size > 0
      val codedWidth = format.getInteger(MediaFormat.KEY_WIDTH, 0)
      val codedHeight = format.getInteger(MediaFormat.KEY_HEIGHT, 0)
      val pitch = format.getInteger(MediaFormat.KEY_STRIDE, 0)
      val rows = format.getInteger(MediaFormat.KEY_SLICE_HEIGHT, 0)
      val left = format.getInteger(MediaFormat.KEY_CROP_LEFT, 0)
      val top = format.getInteger(MediaFormat.KEY_CROP_TOP, 0)
      val right = format.getInteger(MediaFormat.KEY_CROP_RIGHT, codedWidth - 1)
      val bottom = format.getInteger(MediaFormat.KEY_CROP_BOTTOM, codedHeight - 1)
      val crop = right.toLong() + 1 - left == width.toLong() && bottom.toLong() + 1 - top == height.toLong()
      return if (raw && origin && crop) {
        LinearP010Output(
          HdrAnalysisDecoder.Region(width, height, left, top),
          HdrAnalysisDecoder.LinearP010(codedWidth, codedHeight, pitch, rows)
        )
      } else {
        null
      }
    }
  }
}
