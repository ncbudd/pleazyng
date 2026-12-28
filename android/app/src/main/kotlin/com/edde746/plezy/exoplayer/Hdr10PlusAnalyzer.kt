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
  private val init: ByteArray,
  fps: Float,
  private val emit: (ByteArray, Long, Int) -> Unit
) {
  companion object {
    const val MAX_BYTES = 16 * 1024 * 1024
    private const val MAX_PICTURES = 16
    private const val FRAME_BUDGET_NS = 850_000_000L
    private const val DEFAULT_FPS = 30f
    private const val MAX_FPS = 120f
    private const val MAX_DEBT_FRAMES = 4L
    private const val TEMPORAL_ID_MASK = 7
    private const val HEVC_VCL_LIMIT = 32
    private const val HEVC_TYPE_MASK = 0x7e
    private const val SHORT_PREFIX = 3
    private const val LONG_PREFIX = 4
    private const val HEADER_SIZE = 2
    private const val MAX_RESPONSE_BYTES = 256
    private const val SERIAL_BYTES = 8
    private val HDR10_PLUS_ID = byteArrayOf(0xb5.toByte(), 0, 0x3c, 0, 1, 4)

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

  private external fun create(csd: ByteArray): Long
  private external fun send(ptr: Long, data: ByteArray?, serial: Long): Boolean
  private external fun receive(ptr: Long): ByteArray?
  private external fun destroy(ptr: Long)

  private class UnitData(val bytes: ByteArray, val time: Long, val flags: Int, val id: Long, val vcl: Int) {
    var sei: ByteArray? = null
  }

  private val queue = ArrayDeque<UnitData>()
  private var bytes = 0
  private var serial = 0L
  private var ptr = 0L
  private var stopped = false
  private var debtNs = 0L
  private val budget = (FRAME_BUDGET_NS / (if (fps in 1f..MAX_FPS) fps else DEFAULT_FPS)).toLong()

  // Null output means that the stream should continue as ordinary HEVC.
  val active: Boolean get() = !stopped
  @Volatile var generated = 0L
    private set

  fun discard() {
    if (ptr != 0L) destroy(ptr)
    ptr = 0
    queue.clear()
    bytes = 0
    debtNs = 0L
    serial = 0
  }

  fun end() {
    if (ptr != 0L && send(ptr, null, 0)) drain()
    stop()
  }

  private fun stop() {
    stopped = true
    if (ptr != 0L) destroy(ptr)
    ptr = 0
    while (queue.isNotEmpty()) {
      val frame = queue.removeFirst()
      emit(frame.bytes, frame.time, frame.flags)
    }
    bytes = 0
  }

  fun offer(data: ByteArray, time: Long, flags: Int) {
    val start = System.nanoTime()
    val vcl = firstSlice(data)
    val full = queue.size >= MAX_PICTURES || data.size > MAX_BYTES - bytes
    if (stopped || vcl < 0 || full) {
      stop()
      emit(data, time, flags)
      return
    }
    if (ptr == 0L) {
      ptr = try {
        System.loadLibrary("dovi_bridge")
        create(init)
      } catch (_: LinkageError) { 0L }
    }
    queue.addLast(UnitData(data, time, flags, ++serial, vcl))
    bytes += data.size
    if (ptr == 0L || !send(ptr, data, serial) || !drain()) {
      stop()
      return
    }
    // A frame-threaded decoder finishes in bursts. Charge actual elapsed
    // time, including scanning and insertion, against 85% of a frame period.
    // One fast packet cannot hide sustained overload or build up credit.
    debtNs = maxOf(0L, debtNs + (System.nanoTime() - start) - budget)
    if (debtNs >= MAX_DEBT_FRAMES * budget) stop()
  }

  private fun drain(): Boolean {
    var response = receive(ptr)
    while (response != null && response.isNotEmpty()) {
      val minimumSize = SERIAL_BYTES + HEADER_SIZE + 2
      val frame = if (response.size in minimumSize..MAX_RESPONSE_BYTES) {
        val id = ByteBuffer.wrap(response).long
        queue.firstOrNull { it.id == id }
      } else null
      if (frame == null || frame.sei != null) return false
      frame.sei = response
      response = if (emitReady()) receive(ptr) else null
    }
    return response != null
  }

  private fun emitReady(): Boolean {
    while (queue.isNotEmpty()) {
      val head = queue.first
      val sei = head.sei ?: break
      val i = head.vcl
      val prefix = if (head.bytes[i + 2].toInt() == 1) SHORT_PREFIX else LONG_PREFIX
      val tid = head.bytes[i + prefix + 1].toInt() and TEMPORAL_ID_MASK
      if (tid == 0) return false
      sei[SERIAL_BYTES + 1] = tid.toByte()
      val inserted = LONG_PREFIX + sei.size - SERIAL_BYTES
      val output = ByteArray(head.bytes.size + inserted)
      head.bytes.copyInto(output, 0, 0, i)
      output[i + LONG_PREFIX - 1] = 1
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
