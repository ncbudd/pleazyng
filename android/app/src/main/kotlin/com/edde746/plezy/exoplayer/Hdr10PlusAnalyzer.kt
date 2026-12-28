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
  private var slow = 0
  private val budget = (750_000_000L / (if (fps in 1f..120f) fps else 30f)).toLong()

  // Null output means that the stream should continue as ordinary HEVC.
  val active: Boolean get() = !stopped
  @Volatile var generated = 0L
    private set

  fun discard() {
    if (ptr != 0L) destroy(ptr)
    ptr = 0
    queue.clear()
    bytes = 0
    slow = 0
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

  private fun firstSlice(data: ByteArray): Int {
    var i = 0
    var slice = -1
    while (i + 5 <= data.size) {
      // An authored T.35 payload anywhere in the AU wins, including a
      // second SEI message. Its identifier cannot require escaping.
      if (data[i] == 0xb5.toByte() && i + 6 < data.size && data[i + 1].toInt() == 0 &&
        data[i + 2].toInt() == 60 && data[i + 5].toInt() == 4) return -1
      if (slice < 0 && data[i].toInt() == 0 && data[i+1].toInt() == 0 && data[i+2].toInt() == 1 &&
        ((data[i+3].toInt() and 0x7e) ushr 1) < 32) {
        slice = if (i > 0 && data[i-1].toInt() == 0) i-1 else i
      }
      ++i
    }
    return slice
  }

  fun offer(data: ByteArray, time: Long, flags: Int) {
    val vcl = firstSlice(data)
    if (stopped || vcl < 0 || queue.size >= 16 || data.size > 16 * 1024 * 1024 - bytes) {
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
    val start = System.nanoTime()
    if (ptr == 0L || !send(ptr, data, serial) || !drain()) {
      stop()
      return
    }
    // Never starve playback to sustain an optional second HEVC decoder.
    slow = if (System.nanoTime() - start > budget) slow + 1 else maxOf(0, slow - 1)
    if (slow >= 4) stop()
  }

  private fun drain(): Boolean {
    while (true) {
      val response = receive(ptr) ?: return false
      if (response.isEmpty()) return true
      if (response.size !in 12..256) return false
      val id = ByteBuffer.wrap(response).long
      val frame = queue.firstOrNull { it.id == id } ?: return false
      if (frame.sei != null) return false
      frame.sei = response
      while (queue.isNotEmpty()) {
        val head = queue.first
        val sei = head.sei ?: break
        val i = head.vcl
        val prefix = if (head.bytes[i + 2].toInt() == 1) 3 else 4
        val tid = head.bytes[i + prefix + 1].toInt() and 7
        if (tid == 0) return false
        sei[9] = tid.toByte()
        val output = ByteArray(head.bytes.size + sei.size - 4)
        head.bytes.copyInto(output, 0, 0, i)
        output[i + 3] = 1
        sei.copyInto(output, i + 4, 8)
        head.bytes.copyInto(output, i + sei.size - 4, i)
        queue.removeFirst()
        bytes -= head.bytes.size
        generated++
        emit(output, head.time, head.flags)
      }
    }
  }
}
