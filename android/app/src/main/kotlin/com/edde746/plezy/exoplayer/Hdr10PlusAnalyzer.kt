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
    private const val BLA = 16
    private const val CRA = 21
    private const val RADL = 6
    private const val RASL = 8
    private const val RASL_R = 9
    private const val PREFIX_SEI = 39
    private const val SUFFIX_SEI = 40
    private const val MAX_COOLDOWN_SECONDS = 32
    private const val INITIAL_COOLDOWN_SECONDS = 2
    private const val BUFFERED_RETRY_SECONDS = 4
    private const val TEMPORAL_ID_MASK = 7
    private const val HEVC_VCL_LIMIT = 32
    private const val HEVC_TYPE_MASK = 0x7e
    private const val FORBIDDEN_OR_LAYER_BIT = 0x81
    private const val SHORT_PREFIX = 3
    private const val LONG_PREFIX = 4
    private const val HEADER_SIZE = 2
    private const val MAX_RESPONSE_BYTES = 256
    private const val SERIAL_BYTES = 8

    // MediaCodec and FFmpeg accept Annex B. Keep the original sample
    // and all its length fields for downstream output.
    private fun annexB(copy: ByteArray): ByteArray? {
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

    // Return the header after 00 00 01. A byte other than 0 or 1 cannot be
    // part of that pattern, so skip over most of a compressed slice.
    private fun nextHeader(data: ByteArray, from: Int): Int {
      var i = from + 2
      while (i < data.size - HEADER_SIZE) {
        when (data[i].toInt()) {
          0 -> i++
          1 -> {
            if (data[i - 1].toInt() == 0 && data[i - 2].toInt() == 0) return i + 1
            i += SHORT_PREFIX
          }
          else -> i += SHORT_PREFIX
        }
      }
      return data.size
    }

    private fun pictureType(input: ByteArray, vcl: Int): Int {
      val prefix = if (input[vcl + 2].toInt() == 1) SHORT_PREFIX else LONG_PREFIX
      return (input[vcl + prefix].toInt() and HEVC_TYPE_MASK) ushr 1
    }

    private fun startCode(data: ByteArray, header: Int): Int {
      val long = header >= LONG_PREFIX && data[header - LONG_PREFIX].toInt() == 0
      return header - if (long) LONG_PREFIX else SHORT_PREFIX
    }

    // Exactly one base picture per sample. Do not read the next start
    // code as the continuation flag of a truncated slice.
    private fun validSlice(data: ByteArray, header: Int, end: Int, first: Boolean): Boolean {
      val base = data[header].toInt() and FORBIDDEN_OR_LAYER_BIT == 0
      val temporal = data[header + 1].toInt() in 1..TEMPORAL_ID_MASK
      val payload = header + HEADER_SIZE
      return base && temporal && payload < end && (data[payload] < 0) == first
    }

    private fun firstSlice(data: ByteArray, sei: DvBitstreamSanitizer): Int {
      var header = nextHeader(data, 0)
      var slice = -1
      while (header < data.size) {
        val type = (data[header].toInt() and HEVC_TYPE_MASK) ushr 1
        val next = nextHeader(data, header + HEADER_SIZE)
        val end = if (next == data.size) next else startCode(data, next)
        // Only SEI can carry authored ST 2094-40. Do not search compressed
        // picture data for accidental matches.
        val invalid = when {
          type == PREFIX_SEI || type == SUFFIX_SEI -> sei.hasHdr10Plus(data, header + HEADER_SIZE, end)
          type < HEVC_VCL_LIMIT -> !validSlice(data, header, end, slice < 0)
          else -> false
        }
        if (invalid) return -1
        if (type < HEVC_VCL_LIMIT && slice < 0) slice = startCode(data, header)
        header = next
      }
      return slice
    }
  }

  private class Framing(val lengths: Boolean, val wrapped: Boolean)
  private class UnitData(
    val bytes: ByteArray,
    val time: Long,
    val flags: Int,
    val id: Long,
    val vcl: Int,
    val framing: Framing
  ) {
    var sei: ByteArray? = null
    var passThrough = false
  }

  private val queue = ArrayDeque<UnitData>()
  private val seiReader = DvBitstreamSanitizer()
  private var bytes = 0
  private var serial = 0L
  private val decoder = HdrAnalysisDecoder(init, accelerate)
  val provider: String get() = decoder.provider
  private var stopped = false
  private var softwareOnly = false
  val timing = HdrAnalysisTiming(fps)
  private var cooldown = INITIAL_COOLDOWN_SECONDS
  private var skip = 0
  private var forwarded = 0
  private var waitForAccess = false
  private var leading = false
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
    softwareOnly = false
    waitForAccess = false
    leading = false
    skip = 0
    forwarded = 0
    cooldown = INITIAL_COOLDOWN_SECONDS
    stopped = false
  }

  fun end() {
    if (!waitForAccess && !stopped) {
      while (!decoder.submitAndDrain(null, 0, ::drain)) {
        if (!retryBuffered()) break
      }
    }
    stop()
  }

  private fun stop(recoverHardware: Boolean = false) {
    val resume = recoverHardware && decoder.usingHardware
    stopped = true
    decoder.closeDecoder()
    while (queue.isNotEmpty()) {
      val frame = queue.removeFirst()
      emit(frame.bytes, frame.time, frame.flags)
    }
    bytes = 0
    // After an emission we cannot reconstruct the current GOP's references.
    // Resume once at the next IRAP without trying this codec again.
    if (resume) {
      softwareOnly = true
      stopped = false
      waitForAccess = true
      forwarded = 0
      skip = 0
    }
  }

  private fun video(data: ByteArray, lengthPrefixed: Boolean, wrapped: Boolean): ByteArray? {
    val main = if (wrapped) {
      val size = if (data.size >= LONG_PREFIX) ByteBuffer.wrap(data).int else 0
      if (size !in HEADER_SIZE..(data.size - LONG_PREFIX)) return null
      data.copyOfRange(LONG_PREFIX, LONG_PREFIX + size)
    } else if (lengthPrefixed) {
      data.copyOf()
    } else {
      data
    }
    // The analysis copy is already private. Convert its length words in
    // place, keeping the original sample for presentation and replay.
    return if (lengthPrefixed) annexB(main) else main
  }

  fun offer(
    data: ByteArray,
    time: Long,
    flags: Int,
    lengthPrefixed: Boolean = false,
    wrapped: Boolean = false
  ) {
    val start = clock()
    // Drain a stalled auxiliary codec before the waiting queue grows past
    // its bounds. Still inspect this AU for authored metadata and an IRAP.
    val full = queue.size >= MAX_PICTURES || data.size > MAX_BYTES - bytes
    if (!stopped && full) stop(recoverHardware = true)
    val input = if (stopped || data.size > MAX_BYTES) null else video(data, lengthPrefixed, wrapped)
    val vcl = input?.let { firstSlice(it, seiReader) } ?: -1
    if (input == null || vcl < 0) {
      stop()
      emit(data, time, flags)
    } else if (waitForAccess && !resumeAtAccess(input, vcl, start)) {
      emit(data, time, flags)
      // The presentation decoder keeps running during cooldown. Charge
      // passthrough too, so recovery can use real, earned buffer headroom.
      timing.late(start, clock(), emitted = true)
    } else if (!decoder.ensureOpen(softwareOnly)) {
      stop()
      emit(data, time, flags)
    } else {
      val frame = UnitData(
        data,
        time,
        flags,
        ++serial,
        vcl,
        Framing(lengthPrefixed, wrapped)
      )
      submit(frame, input, start)
    }
  }

  private fun submit(frame: UnitData, input: ByteArray, start: Long) {
    val type = pictureType(input, frame.vcl)
    if (serial == 1L) {
      leading = type in BLA..CRA
    } else if (type !in RADL..RASL_R) {
      leading = false
    }
    frame.passThrough = leading && type in RASL..RASL_R
    queue.addLast(frame)
    bytes += frame.bytes.size
    val submitted = if (frame.passThrough) emitReady() else decoder.submitAndDrain(input, serial, ::drain)
    if (!submitted && !retryBuffered()) {
      stop(recoverHardware = true)
      return
    }
    // A frame-threaded decoder finishes in bursts. Charge actual elapsed
    // time for submission, analysis and insertion, against 85% of a frame period.
    if (timing.late(start, clock(), serial > queue.size)) {
      stop()
      overruns++
      stopped = false
      waitForAccess = true
      forwarded = 0
      skip = (cooldown * timing.fps).toInt()
      cooldown = minOf(cooldown * 2, MAX_COOLDOWN_SECONDS)
    } else if (timing.caughtUp && serial >= cooldown * timing.fps) {
      // Widely separated pauses are independent, not a progressively
      // slower decoder. Only back off when the new attempt also runs late.
      cooldown = INITIAL_COOLDOWN_SECONDS
    }
  }

  // Continue checking every access unit
  // during cooldown, so even one authored SEI permanently suppresses generation.
  // For a fresh decoder, RASL pictures following the first IRAP can require
  // missing pre-seek references. Keep them in presentation decoder input order
  // but do not ask the new auxiliary decoder for their suppressed output.
  private fun resumeAtAccess(input: ByteArray, vcl: Int, now: Long): Boolean {
    // A missed batch used to suppress every retry for up to 32 seconds,
    // even after the player recovered a full buffer. Never relax the work
    // budget or restart between random access pictures.
    val due = skip == 0 || (forwarded >= BUFFERED_RETRY_SECONDS * timing.fps && timing.canRetry(now))
    if (!due || pictureType(input, vcl) !in BLA..CRA) {
      if (skip > 0) {
        skip--
        forwarded++
      }
      return false
    }
    timing.restart()
    serial = 0L
    waitForAccess = false
    return true
  }

  // Some codecs accept the configuration, then expose only eight-bit or
  // Surface output. Replay only an intact prefix, never interdependent
  // frames after the first reference has already been emitted.
  private fun retryBuffered(): Boolean {
    while (decoder.usingHardware && queue.peekFirst()?.id == 1L) {
      // Some codecs start successfully but cannot return 10-bit images.
      // Release the old codec before reserving another instance. If the
      // replacement emits anything, we no longer own an intact prefix.
      val replacement = decoder.replacement
      decoder.closeDecoder()
      queue.forEach { it.sei = null }
      if (!decoder.ensureOpen(softwareOnly = replacement == null, replacement = replacement)) break
      softwareOnly = !decoder.usingHardware
      val replayed = queue.toList().all { frame ->
        if (frame.passThrough) return@all true
        val input = video(frame.bytes, frame.framing.lengths, frame.framing.wrapped)
        input != null && decoder.submitAndDrain(input, frame.id, ::drain)
      }
      if (replayed) return true
    }
    return false
  }

  private fun drain(): Boolean {
    var response = decoder.poll()
    while (response != null && response.isNotEmpty()) {
      val minimumSize = SERIAL_BYTES + HEADER_SIZE + 2
      val frame = if (response.size in minimumSize..MAX_RESPONSE_BYTES) {
        val id = ByteBuffer.wrap(response).long
        queue.firstOrNull { it.id == id }
      } else {
        null
      }
      if (frame == null || frame.sei != null) return false
      frame.sei = response
      response = if (emitReady()) decoder.poll() else null
    }
    return response != null
  }

  private fun emitReady(): Boolean {
    while (queue.isNotEmpty()) {
      val head = queue.first
      if (head.passThrough) {
        queue.removeFirst()
        bytes -= head.bytes.size
        emit(head.bytes, head.time, head.flags)
      } else {
        val sei = head.sei ?: break
        val i = head.vcl + if (head.framing.wrapped) LONG_PREFIX else 0
        val prefix = if (!head.framing.lengths && head.bytes[i + 2].toInt() == 1) SHORT_PREFIX else LONG_PREFIX
        val tid = head.bytes[i + prefix + 1].toInt() and TEMPORAL_ID_MASK
        if (tid == 0) return false
        sei[SERIAL_BYTES + 1] = tid.toByte()
        val inserted = LONG_PREFIX + sei.size - SERIAL_BYTES
        val output = ByteArray(head.bytes.size + inserted)
        head.bytes.copyInto(output, 0, 0, i)
        if (head.framing.wrapped) ByteBuffer.wrap(output).putInt(0, ByteBuffer.wrap(head.bytes).int + inserted)
        if (head.framing.lengths) {
          ByteBuffer.wrap(output).putInt(i, sei.size - SERIAL_BYTES)
        } else {
          output[i + LONG_PREFIX - 1] = 1
        }
        sei.copyInto(output, i + LONG_PREFIX, SERIAL_BYTES)
        head.bytes.copyInto(output, i + inserted, i)
        queue.removeFirst()
        bytes -= head.bytes.size
        generated++
        emit(output, head.time, head.flags)
      }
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
    val replacement: (() -> Auxiliary?)? get() = null
  }

  data class Region(val width: Int, val height: Int, val left: Int = 0, val top: Int = 0) {
    fun visible(buffers: Array<ByteBuffer>, strides: IntArray): Array<ByteBuffer>? {
      val aligned = left >= 0 && top >= 0 && (left or top) and 1 == 0
      return if (!aligned || buffers.size != P010_PLANES || strides.size != P010_PLANES) {
        null
      } else {
        Array(P010_PLANES) { i ->
          val rows = if (i == 0) top else top / 2
          val plane = buffers[i].duplicate()
          val offset = rows.toLong() * strides[i] + 2L * left
          if (strides[i] < 2L * (left.toLong() + width) || offset !in 0L until plane.remaining().toLong()) return null
          plane.position(plane.position() + offset.toInt())
          plane.slice()
        }
      }
    }
  }

  // The only byte-buffer layout we accept is a complete little-endian
  // semiplanar frame, with an explicit Y pitch and allocation height.
  // Keep the UV plane separate from the luma view even when cropping.
  data class LinearP010(val codedWidth: Int, val codedHeight: Int, val pitch: Int, val rows: Int) {
    private fun fits(region: Region): Boolean {
      val coded = codedWidth in 2..MAX_WIDTH && codedHeight in 2..MAX_HEIGHT
      val origin = region.left >= 0 && region.top >= 0
      val visible = region.width in 2..codedWidth && region.height in 2..codedHeight
      val inside = region.left <= codedWidth - region.width && region.top <= codedHeight - region.height
      val odd = codedWidth or codedHeight or rows or pitch or region.width or region.height or region.left or region.top
      val valid = coded && origin && visible
      return valid && inside && (odd and 1) == 0
    }

    fun planes(buffer: ByteBuffer, region: Region): Array<ByteBuffer>? {
      val dimensions = fits(region) && pitch in (2 * codedWidth)..MAX_PITCH && rows in codedHeight..MAX_ROWS
      val luma = pitch.toLong() * rows
      val complete = buffer.isDirect && buffer.position() == 0 && buffer.remaining().toLong() == luma + luma / 2
      if (!dimensions || !complete) return null
      val y = buffer.duplicate()
      y.limit(luma.toInt())
      val uv = buffer.duplicate()
      uv.position(luma.toInt())
      return arrayOf(y.slice(), uv.slice())
    }

    fun measure(owner: HdrAnalysisDecoder, id: Long, region: Region, buffer: ByteBuffer): ByteArray? {
      val views = planes(buffer, region) ?: return null
      val result = owner.measureP010(id, region, views, intArrayOf(pitch, pitch))
      if (result != null) owner.provider = "MediaCodec P010 buffer"
      return result
    }

    private companion object {
      const val MAX_WIDTH = 4096
      const val MAX_HEIGHT = 2304
      const val MAX_ROWS = 4096
      const val MAX_PITCH = 65536
    }
  }

  fun measureP010(
    id: Long,
    region: Region,
    buffers: Array<ByteBuffer>,
    strides: IntArray
  ): ByteArray? {
    // Some producers expose the interleaved CbCr plane as one buffer.
    // Derive the Cr view from its current position without copying samples.
    // DirectBufferCapacity ignores limit and position. Slice all three
    // views to the accessible range before handing them to the workers.
    val paired = buffers.size == SEMIPLANAR && strides.size == SEMIPLANAR
    val planes = if (paired) splitChroma(buffers) else buffers
    val pitch = if (paired) strides + strides[1] else strides
    val visible = region.visible(planes, pitch) ?: return null
    return analyzeP010(ptr, id, intArrayOf(region.width, region.height), visible, pitch)
  }

  private companion object {
    const val INPUT_RETRIES = 2
    const val P010_PLANES = 3
    const val SEMIPLANAR = 2
    const val CHROMA_BYTES = 4

    fun splitChroma(buffers: Array<ByteBuffer>): Array<ByteBuffer> {
      val cr = buffers[1].duplicate()
      if (cr.remaining() < CHROMA_BYTES) return emptyArray()
      cr.position(cr.position() + 2)
      return buffers + cr
    }
  }

  private external fun analyzeP010(
    ptr: Long,
    id: Long,
    size: IntArray,
    buffers: Array<ByteBuffer>,
    strides: IntArray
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
  private var replaced = false
  val replacement: (() -> Auxiliary?)? get() = if (replaced) null else hardware?.replacement

  // A codec may need an output image released before it can accept another
  // input (including EOS). Retry only if it did not consume the packet.
  fun submitAndDrain(data: ByteArray?, id: Long, drain: () -> Boolean): Boolean {
    fun feed() = hardware?.submit(data, id) ?: (ptr != 0L && send(ptr, data, id))
    var retries = 0
    while (!feed()) {
      if (hardware?.inputBlocked != true || retries >= INPUT_RETRIES || !drain()) return false
      retries++
    }
    return drain()
  }

  fun ensureOpen(softwareOnly: Boolean = false, replacement: (() -> Auxiliary?)? = null): Boolean {
    if (ptr != 0L || hardware != null) return true
    try {
      System.loadLibrary("dovi_bridge")
      replaced = replacement != null
      hardware = if (softwareOnly) null else (replacement ?: accelerate)?.invoke()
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
internal class HdrAnalysisTiming(private val declaredFps: Float) {
  companion object {
    private const val DEFAULT_FPS = 30f
    private const val MAX_FPS = 120f
    private const val SECOND_BUDGET_NS = 850_000_000L
    private const val MAX_DEBT_FRAMES = 4L
    private const val PRIMING_FRAMES = 8
    private const val MAX_PRIMING_NS = 250_000_000L
    private const val RECOVERED_NS = 2 * MAX_PRIMING_NS
    private const val MAX_BUFFER_MS = 6_000L
    private const val SECOND_MS = 1000
    private const val MS_TO_NS = 1_000_000L
    private const val MIN_SPEED = 0.1f
    private const val MAX_SPEED = 8f

    fun sourceRate(declared: Float, hint: Float): Float = when {
      declared in 1f..MAX_FPS -> declared
      hint in 1f..MAX_FPS -> hint
      else -> -1f
    }
  }

  @Volatile var fps = sourceRate(declaredFps, DEFAULT_FPS)
    private set

  fun updateRate(hint: Float) {
    val valid = sourceRate(declaredFps, hint)
    if (valid > 0) fps = valid
  }

  private class Playback(val speed: Float, val reserve: Long, val playing: Boolean = false) {
    // Only the extractor modifies this. A fresh observation replaces the
    // ceiling. It never adds to the amount actually earned.
    var remaining = reserve
      private set

    fun expire(idle: Long) {
      remaining = maxOf(0L, remaining - idle)
    }
  }

  // Only a fresh, on-demand open has a guaranteed startup buffering
  // phase. Evaluate the first media second as a batch, including setup.
  // Never spend this window again on a seek, a new format or recovery.
  private class Startup(val frames: Int) {
    var count = 0
    var work = 0L
    var first = 0L

    fun late(start: Long, end: Long, budget: Long): Boolean? {
      if (count == 0) first = start
      count++
      work += end - start
      val cap = frames * budget
      return when {
        work > cap -> true
        count >= frames || end - first >= cap -> null
        else -> false
      }
    }
  }

  @Volatile private var startup: Startup? = null
  fun prebuffer(milliseconds: Int) {
    val frames = (fps * milliseconds.coerceIn(0, SECOND_MS) / SECOND_MS).toInt()
    startup = if (frames > PRIMING_FRAMES) Startup(frames) else null
  }

  @Volatile private var playback = Playback(1f, SECOND_BUDGET_NS)
  private var previousEnd: Long? = null
  private var priming = 0
  private var pendingNs = 0L
  private var debtNs = 0L
  val caughtUp: Boolean get() = debtNs <= 0L

  fun update(bufferMs: Long, speed: Float, playing: Boolean = false, detectedFps: Float = -1f) {
    updateRate(detectedFps)
    if (playing) startup = null
    val rate = if (speed in MIN_SPEED..MAX_SPEED) speed else 1f
    // Reserve no more than half of known read-ahead, capped at three seconds.
    val earnedLimit = (bufferMs.coerceIn(0, MAX_BUFFER_MS) * MS_TO_NS / 2 / rate).toLong()
    playback = Playback(rate, minOf(MAX_BUFFER_MS * MS_TO_NS / 2, earnedLimit), playing)
  }

  fun reset() {
    startup = null
    debtNs = 0L
    pendingNs = 0L
    previousEnd = null
    priming = 0
    playback = Playback(playback.speed, SECOND_BUDGET_NS)
  }

  // Require both real playout headroom and repaid work. Merely reporting a
  // large buffer, pausing, or waiting for input never earns an early retry.
  fun canRetry(now: Long): Boolean {
    val current = playback
    val idle = maxOf(0L, now - (previousEnd ?: return false))
    return current.playing && debtNs <= -RECOVERED_NS && current.remaining - idle >= RECOVERED_NS
  }

  fun restart() {
    // The old decoder is gone but the player's buffered video is still
    // queued. Retain only credit earned after paying off the overrun.
    debtNs = minOf(0L, debtNs)
    priming = PRIMING_FRAMES
    pendingNs = 0L
    startup = null
  }

  fun late(start: Long, end: Long, emitted: Boolean): Boolean {
    val current = playback
    val budget = (SECOND_BUDGET_NS / (fps * current.speed)).toLong()
    // A frame-threaded decoder can queue several access units before it
    // produces the first picture. Bound that cold start separately. Charge
    // its full time and return to the normal threshold within eight inputs.
    if (previousEnd == null && !emitted) priming = PRIMING_FRAMES
    val idle = maxOf(0L, start - (previousEnd ?: start))
    // The player has already subtracted presentation time from its latest
    // buffer reading. Age the limit between updates. Subtracting normal
    // pacing waits from earned credit as well drains it on a full buffer.
    current.expire(idle)
    debtNs = maxOf(-current.remaining, debtNs)
    previousEnd = end
    // Frame-threaded decode does the work of the first batch concurrently.
    // Do not throw away its unused submission time and then charge the
    // entire batch to the last packet. Keep it local to priming, never
    // grant it as read-ahead credit, and expire it on input stalls.
    val primingCredit = maxOf(0L, pendingNs - idle)
    // New submissions before the first output cannot grow any retained
    // credit. Keep it separate from this decoder's priming allowance.
    val retained = if (emitted) 0L else minOf(0L, debtNs)
    val net = debtNs - retained + (end - start) - budget
    val consumed = minOf(primingCredit, maxOf(0L, net))
    pendingNs = if (!emitted && priming > 1) {
      minOf(MAX_PRIMING_NS, primingCredit - consumed + maxOf(0L, -net))
    } else {
      0L
    }
    debtNs = maxOf(if (emitted) -current.remaining else retained, retained + net - consumed)
    if (priming > 0) priming--
    val allowance = minOf(MAX_PRIMING_NS, PRIMING_FRAMES * budget) * priming / PRIMING_FRAMES
    val normal = debtNs >= MAX_DEBT_FRAMES * budget + allowance
    val initial = startup?.late(start, end, budget)
    if (initial == null) startup = null
    return initial ?: normal
  }
}
