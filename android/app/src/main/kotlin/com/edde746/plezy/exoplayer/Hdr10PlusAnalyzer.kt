package com.edde746.plezy.exoplayer

import java.nio.ByteBuffer
import java.util.ArrayDeque

/**
 * Generate ST 2094-40 from the decoded HDR10-compatible pictures. The extra
 * decoder never supplies presentation pixels. Preserve compressed slices,
 * sample order and extractor timestamps, including reordered B pictures.
 * Owned and called exclusively by the extractor thread.
 */
internal class Hdr10PlusAnalyzer(
  init: ByteArray,
  fps: Float,
  accelerate: (() -> HdrAnalysisDecoder.Auxiliary?)? = null,
  private val emit: (ByteArray, Long, Int) -> Unit
) {
  companion object {
    const val MAX_BYTES = 16 * 1024 * 1024
    private const val MAX_PICTURES = 16
    private const val DEFAULT_FPS = 30f
    private const val MAX_FPS = 120f
    private const val IDR_WITH_RADL = 19
    private const val IDR_NO_LEADING = 20
    private const val MAX_COOLDOWN_SECONDS = 32
    private const val INITIAL_COOLDOWN_SECONDS = 2
    private const val TEMPORAL_ID_MASK = 7
    private const val HEVC_VCL_LIMIT = 32
    private const val HEVC_TYPE_MASK = 0x7e
    private const val SHORT_PREFIX = 3
    private const val LONG_PREFIX = 4
    private const val HEADER_SIZE = 2
    private const val MAX_RESPONSE_BYTES = 256
    private const val SERIAL_BYTES = 8
    private val HDR10_PLUS_ID = byteArrayOf(0xb5.toByte(), 0, 0x3c, 0, 1, 4)

    // MediaCodec and FFmpeg accept Annex B. Keep the original sample
    // and all its length fields for downstream output.
    private fun annexB(data: ByteArray): ByteArray? {
      val copy = data.copyOf()
      val bytes = ByteBuffer.wrap(copy)
      while (bytes.remaining() >= LONG_PREFIX) {
        val index = bytes.position()
        val size = bytes.int
        if (size !in HEADER_SIZE..bytes.remaining()) return null
        bytes.putInt(index, 1)
        bytes.position(bytes.position() + size)
      }
      return if (bytes.hasRemaining()) null else copy
    }

    private fun firstSlice(data: ByteArray): Int {
      var i = 0
      var slice = -1
      while (i + SHORT_PREFIX + HEADER_SIZE <= data.size) {
        // Keep authored ST 2094-40, including suffix SEI and co-packed messages.
        if (data[i] == HDR10_PLUS_ID.first() && data.size - i >= HDR10_PLUS_ID.size &&
          HDR10_PLUS_ID.indices.all { data[i + it] == HDR10_PLUS_ID[it] }) return -1
        val prefix = data[i].toInt() == 0 && data[i + 1].toInt() == 0 && data[i + 2].toInt() == 1
        if (slice < 0 && prefix && ((data[i + SHORT_PREFIX].toInt() and HEVC_TYPE_MASK) ushr 1) < HEVC_VCL_LIMIT) {
          slice = if (i > 0 && data[i - 1].toInt() == 0) i - 1 else i
        }
        ++i
      }
      return slice
    }
  }

  private class Framing(val lengths: Boolean, val wrapped: Boolean)
  private class UnitData(
    val bytes: ByteArray, val time: Long, val flags: Int, val id: Long, val vcl: Int, val framing: Framing
  ) {
    var sei: ByteArray? = null
  }

  private val queue = ArrayDeque<UnitData>()
  private var bytes = 0
  private var serial = 0L
  private val decoder = HdrAnalysisDecoder(init, accelerate)
  val provider: String get() = decoder.provider
  private var stopped = false
  private val rate = if (fps in 1f..MAX_FPS) fps else DEFAULT_FPS
  val timing = HdrAnalysisTiming(rate)
  private var cooldown = INITIAL_COOLDOWN_SECONDS
  private var skip = 0
  private var waitForIdr = false
  internal var clock: () -> Long = System::nanoTime
  @Volatile var overruns = 0
    private set

  // Null output means that the stream should continue as ordinary HEVC.
  val active: Boolean get() = !stopped
  @Volatile var generated = 0L
    private set

  fun discard() {
    decoder.closeDecoder()
    queue.clear()
    timing.reset()
    bytes = 0
    serial = 0
    waitForIdr = false
    skip = 0
    cooldown = INITIAL_COOLDOWN_SECONDS
    stopped = false
  }

  fun end() {
    if (!waitForIdr && !stopped) {
      if (!decoder.submitAndDrain(null, 0, ::drain) && retryBuffered()) {
        decoder.submitAndDrain(null, 0, ::drain)
      }
    }
    stop()
  }

  private fun stop() {
    stopped = true
    decoder.closeDecoder()
    while (queue.isNotEmpty()) {
      val frame = queue.removeFirst()
      emit(frame.bytes, frame.time, frame.flags)
    }
    bytes = 0
  }

  private fun video(data: ByteArray, lengthPrefixed: Boolean, wrapped: Boolean): ByteArray? {
    val main = if (wrapped) {
      val size = if (data.size >= LONG_PREFIX) ByteBuffer.wrap(data).int else 0
      if (size !in HEADER_SIZE..(data.size - LONG_PREFIX)) return null
      data.copyOfRange(LONG_PREFIX, LONG_PREFIX + size)
    } else data
    return if (lengthPrefixed) annexB(main) else main
  }

  fun offer(
    data: ByteArray, time: Long, flags: Int, lengthPrefixed: Boolean = false, wrapped: Boolean = false
  ) {
    val start = clock()
    val full = stopped || queue.size >= MAX_PICTURES || data.size > MAX_BYTES - bytes
    val input = if (full) null else video(data, lengthPrefixed, wrapped)
    val vcl = input?.let { firstSlice(it) } ?: -1
    if (input == null || vcl < 0) {
      stop()
      emit(data, time, flags)
    } else if (waitForIdr && !resumeAtIdr(input, vcl)) {
      emit(data, time, flags)
    } else if (!decoder.ensureOpen()) {
      stop()
      emit(data, time, flags)
    } else {
      submit(UnitData(data, time, flags, ++serial, vcl + if (wrapped) LONG_PREFIX else 0,
        Framing(lengthPrefixed, wrapped)), input, start)
    }
  }

  private fun submit(frame: UnitData, input: ByteArray, start: Long) {
    queue.addLast(frame)
    bytes += frame.bytes.size
    val submitted = decoder.submitAndDrain(input, serial, ::drain)
    if (!submitted && !retryBuffered()) {
      stop()
      return
    }
    // A frame-threaded decoder finishes in bursts. Charge actual elapsed
    // time for submission, analysis and insertion, against 85% of a frame period.
    if (timing.late(start, clock(), serial > queue.size)) {
      stop()
      overruns++
      stopped = false
      waitForIdr = true
      skip = (cooldown * rate).toInt()
      cooldown = minOf(cooldown * 2, MAX_COOLDOWN_SECONDS)
    } else if (timing.caughtUp && serial >= cooldown * rate) {
      // Widely separated pauses are independent, not a progressively
      // slower decoder. Only back off when the new attempt also runs late.
      cooldown = INITIAL_COOLDOWN_SECONDS
    }
  }

  // Only a timing failure is transient. Continue checking every access unit
  // during cooldown, so even one authored SEI permanently suppresses generation.
  // Reset the auxiliary decoder at a closed random access point. A CRA can
  // have leading pictures needing old references, so keep waiting in that case.
  private fun resumeAtIdr(input: ByteArray, vcl: Int): Boolean {
    if (skip > 0) {
      skip--
      return false
    }
    val prefix = if (input[vcl + 2].toInt() == 1) SHORT_PREFIX else LONG_PREFIX
    val type = (input[vcl + prefix].toInt() and HEVC_TYPE_MASK) ushr 1
    if (type == IDR_WITH_RADL || type == IDR_NO_LEADING) {
      timing.reset()
      serial = 0L
      waitForIdr = false
    }
    return !waitForIdr
  }

  // Some codecs accept the configuration, then expose only eight-bit or
  // Surface output. Replay only an intact prefix, never interdependent
  // frames after the first reference has already been emitted.
  private fun retryBuffered(): Boolean {
    if (!decoder.usingHardware || queue.peekFirst()?.id != 1L) return false
    decoder.closeDecoder()
    queue.forEach { it.sei = null }
    return decoder.ensureOpen(softwareOnly = true) && queue.toList().all { frame ->
      val input = video(frame.bytes, frame.framing.lengths, frame.framing.wrapped)
      input != null && decoder.submitAndDrain(input, frame.id, ::drain)
    }
  }

  private fun drain(): Boolean {
    var response = decoder.poll()
    while (response != null && response.isNotEmpty()) {
      val minimumSize = SERIAL_BYTES + HEADER_SIZE + 2
      val frame = if (response.size in minimumSize..MAX_RESPONSE_BYTES) {
        val id = ByteBuffer.wrap(response).long
        queue.firstOrNull { it.id == id }
      } else null
      if (frame == null || frame.sei != null) return false
      frame.sei = response
      response = if (emitReady()) decoder.poll() else null
    }
    return response != null
  }

  private fun emitReady(): Boolean {
    while (queue.isNotEmpty()) {
      val head = queue.first
      val sei = head.sei ?: break
      val i = head.vcl
      val prefix = if (!head.framing.lengths && head.bytes[i + 2].toInt() == 1) SHORT_PREFIX else LONG_PREFIX
      val tid = head.bytes[i + prefix + 1].toInt() and TEMPORAL_ID_MASK
      if (tid == 0) return false
      sei[SERIAL_BYTES + 1] = tid.toByte()
      val inserted = LONG_PREFIX + sei.size - SERIAL_BYTES
      val output = ByteArray(head.bytes.size + inserted)
      head.bytes.copyInto(output, 0, 0, i)
      if (head.framing.wrapped) ByteBuffer.wrap(output).putInt(0, ByteBuffer.wrap(head.bytes).int + inserted)
      if (head.framing.lengths) ByteBuffer.wrap(output).putInt(i, sei.size - SERIAL_BYTES)
      else output[i + LONG_PREFIX - 1] = 1
      sei.copyInto(output, i + LONG_PREFIX, SERIAL_BYTES)
      head.bytes.copyInto(output, i + inserted, i)
      queue.removeFirst()
      bytes -= head.bytes.size
      generated++
      emit(output, head.time, head.flags)
    }
    return true
  }
}

internal class HdrAnalysisDecoder(private val init: ByteArray, private val accelerate: (() -> Auxiliary?)? = null) {
  interface Auxiliary {
    fun submit(data: ByteArray?, id: Long): Boolean
    fun poll(owner: HdrAnalysisDecoder): ByteArray?
    fun release()
    val inputBlocked: Boolean get() = false
  }

  fun measureP010(id: Long, w: Int, h: Int, buffers: Array<ByteBuffer>, strides: IntArray): ByteArray? =
    analyzeP010(ptr, id, intArrayOf(w, h), buffers, strides)

  private external fun analyzeP010(
    ptr: Long, id: Long, size: IntArray, buffers: Array<ByteBuffer>, strides: IntArray
  ): ByteArray?
  private external fun create(csd: ByteArray?): Long
  private external fun send(ptr: Long, data: ByteArray?, serial: Long): Boolean
  private external fun receive(ptr: Long): ByteArray?
  private external fun destroy(ptr: Long)

  private var ptr = 0L
  private var hardware: Auxiliary? = null
  @Volatile var provider = "none"
    private set

  fun closeDecoder() {
    hardware?.release()
    hardware = null
    if (ptr != 0L) destroy(ptr)
    ptr = 0
  }

  val usingHardware: Boolean get() = hardware != null

  // A codec may need an output image released before it can accept another
  // input (including EOS). Retry only if it did not consume the packet.
  fun submitAndDrain(data: ByteArray?, id: Long, drain: () -> Boolean): Boolean {
    fun feed() = hardware?.submit(data, id) ?: (ptr != 0L && send(ptr, data, id))
    if (!feed()) {
      if (hardware?.inputBlocked != true || !drain() || !feed()) return false
    }
    return drain()
  }

  fun ensureOpen(softwareOnly: Boolean = false): Boolean {
    if (ptr != 0L || hardware != null) return true
    try {
      System.loadLibrary("dovi_bridge")
      hardware = if (softwareOnly) null else accelerate?.invoke()
      // A P010 decoder shares only the measurement workers, not a second HEVC decoder.
      ptr = create(if (hardware == null) init else null)
    } catch (_: LinkageError) {
      closeDecoder()
    }
    provider = when {
      hardware != null -> "MediaCodec P010"
      ptr != 0L -> "FFmpeg"
      else -> "none"
    }
    return hardware != null || ptr != 0L
  }

  fun poll(): ByteArray? {
    val decoder = hardware
    return if (decoder == null) receive(ptr) else decoder.poll(this)
  }

}

/** Charge actual analysis time. Only already earned headroom may absorb bursts.
 * Player samples arrive on the application thread. All accounting and resets
 * run on the extractor thread, without calling Media3 from that thread.
 */
internal class HdrAnalysisTiming(private val fps: Float) {
  private companion object {
    const val SECOND_BUDGET_NS = 850_000_000L
    const val MAX_DEBT_FRAMES = 4L
    const val PRIMING_FRAMES = 8
    const val MAX_PRIMING_NS = 250_000_000L
    const val MAX_BUFFER_MS = 6_000L
    const val MS_TO_NS = 1_000_000L
    const val MIN_SPEED = 0.1f
    const val MAX_SPEED = 8f
  }

  private data class Playback(val speed: Float, val reserve: Long)

  @Volatile private var playback = Playback(1f, SECOND_BUDGET_NS)
  private var previousEnd: Long? = null
  private var priming = 0
  private var debtNs = 0L
  val caughtUp: Boolean get() = debtNs <= 0L

  fun update(bufferMs: Long, speed: Float) {
    val rate = if (speed in MIN_SPEED..MAX_SPEED) speed else 1f
    // Reserve no more than half of known read-ahead, capped at three seconds.
    val earnedLimit = (bufferMs.coerceIn(0, MAX_BUFFER_MS) * MS_TO_NS / 2 / rate).toLong()
    playback = Playback(rate, minOf(MAX_BUFFER_MS * MS_TO_NS / 2, earnedLimit))
  }

  fun reset() {
    debtNs = 0L
    previousEnd = null
    priming = 0
    playback = Playback(playback.speed, SECOND_BUDGET_NS)
  }

  fun late(start: Long, end: Long, emitted: Boolean): Boolean {
    val current = playback
    val budget = (SECOND_BUDGET_NS / (fps * current.speed)).toLong()
    // Network waits or a blocked extractor use up existing credit. A new
    // buffer observation can cap credit but can never create it.
    // A frame-threaded decoder can queue several access units before it
    // produces the first picture. Bound that cold start separately. Charge
    // its full time and return to the normal threshold within eight inputs.
    if (previousEnd == null && !emitted) priming = PRIMING_FRAMES
    val idle = start - (previousEnd ?: start)
    if (debtNs < 0) debtNs = (debtNs + idle).coerceIn(-current.reserve, 0L)
    previousEnd = end
    val floor = if (emitted) -current.reserve else 0L
    debtNs = maxOf(floor, debtNs + (end - start) - budget)
    if (priming > 0) priming--
    val allowance = minOf(MAX_PRIMING_NS, PRIMING_FRAMES * budget) * priming / PRIMING_FRAMES
    return debtNs >= MAX_DEBT_FRAMES * budget + allowance
  }
}
