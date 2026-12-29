// SPDX-License-Identifier: GPL-3.0-or-later
import com.edde746.plezy.exoplayer.Hdr10PlusAnalyzer
import com.edde746.plezy.exoplayer.HdrAnalysisDecoder
import com.edde746.plezy.exoplayer.HdrAnalysisTiming
import java.io.ByteArrayOutputStream
import java.io.DataOutputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder

private fun checkPlanes() {
  val decoder = HdrAnalysisDecoder(byteArrayOf())
  val y = ByteBuffer.allocateDirect(16).order(ByteOrder.LITTLE_ENDIAN)
  for (i in listOf(0, 2, 8, 10)) y.putShort(i, ((if (i < 8) 64 else 940) shl 6).toShort())
  val uv = ByteBuffer.allocateDirect(4).order(ByteOrder.LITTLE_ENDIAN)
  for (i in listOf(0, 2)) uv.putShort(i, (512 shl 6).toShort())
  uv.position(2)
  val v = uv.slice()
  uv.rewind()
  val buffers = arrayOf(y, uv, v)
  val strides = intArrayOf(8, 4, 4)
  val sei = checkNotNull(decoder.measureP010(77L, 2, 2, buffers, strides))
  check(ByteBuffer.wrap(sei).long == 77L)
  check(sei[8].toInt() == 78 && sei[9].toInt() == 1 && sei[10].toInt() == 4)
  check(decoder.measureP010(77L, 2, 2, buffers, intArrayOf(2, 4, 4)) == null)
  buffers[0] = ByteBuffer.allocateDirect(11)
  check(decoder.measureP010(77L, 2, 2, buffers, strides) == null)
  buffers[0] = ByteBuffer.allocate(16)
  check(decoder.measureP010(77L, 2, 2, buffers, strides) == null)
}

// Four-byte HEVC length fields on input and output, including non-VCL NAL units.
private fun ByteArray.asLengths(): ByteArray {
  val out = ByteArrayOutputStream()
  val writer = DataOutputStream(out)
  var start = -1
  var i = 0
  while (i + 2 < size) {
    if (this[i].toInt() == 0 && this[i + 1].toInt() == 0 && this[i + 2].toInt() == 1) {
      val end = if (i > 0 && this[i-1].toInt() == 0) i-1 else i
      if (start >= 0) {
        writer.writeInt(end - start)
        writer.write(this, start, end - start)
      }
      start = i + 3
    }
    i++
  }
  check(start >= 0)
  writer.writeInt(size - start)
  writer.write(this, start, size - start)
  return out.toByteArray()
}

private class BrokenImageDecoder : HdrAnalysisDecoder.Auxiliary {
  private var count = 0
  var released = false
  override fun submit(data: ByteArray?, id: Long): Boolean {
    check(data != null && ByteBuffer.wrap(data).int == 1)
    check(id == (++count).toLong())
    return true
  }

  override fun poll(owner: HdrAnalysisDecoder): ByteArray? = if (count < 3) ByteArray(0) else null
  override fun release() {
    check(!released)
    released = true
  }
}

private fun ByteArray.wrapped(): ByteArray = ByteBuffer.allocate(size + 10)
  .putInt(size).put(this).put(byteArrayOf(0, 0, 0, 1, 78, 1)).array()

private fun checkWrapped(csd: ByteArray, frames: List<ByteArray>, expected: List<ByteArray>) {
  var count = 0
  val analyzer = Hdr10PlusAnalyzer(csd, 1f) { bytes, time, flags ->
    check(flags == 42 && time == count.toLong())
    check(bytes.contentEquals(expected[count++].wrapped()))
  }
  frames.forEachIndexed { index, data -> analyzer.offer(data.wrapped(), index.toLong(), 42, wrapped = true) }
  analyzer.end()
  check(count == frames.size && analyzer.generated == count.toLong())
}

internal fun checkInputs(csd: ByteArray, frames: List<ByteArray>, expected: List<ByteArray>) {
  checkPlanes()
  checkRecovery(csd, frames, expected)
  checkBlockedInput(csd, frames.first())
  checkTiming()
  checkWrapped(csd, frames, expected)
  val hardware = BrokenImageDecoder()
  var count = 0
  val analyzer = Hdr10PlusAnalyzer(csd, 1f, { hardware }) { data, time, flags ->
    check(time == count.toLong() && flags == 0)
    check(data.contentEquals(expected[count++].asLengths()))
  }
  frames.forEachIndexed { index, data -> analyzer.offer(data.asLengths(), index.toLong(), 0, lengthPrefixed = true) }
  analyzer.end()
  check(hardware.released && analyzer.provider == "FFmpeg")
  check(count == frames.size && analyzer.generated == count.toLong())
  println("Checked P010 bounds, decoder failover and length-prefixed replay of $count frames")
}

private fun checkRecovery(csd: ByteArray, frames: List<ByteArray>, expected: List<ByteArray>) {
  // A five-second stall exhausts even the 1 fps test budget on the first AU.
  // The two cooldown pictures, a non-IDR and a CRA must pass untouched.
  val leading = listOf(frames[0], frames[1], frames[2],
    byteArrayOf(0, 0, 1, 2, 1, -128), byteArrayOf(0, 0, 1, 42, 1, -128))
  for (hybrid in listOf(false, true)) {
    val start = if (hybrid) listOf(frames[0], expected[1]) else leading
    val wanted = start + if (hybrid) frames else expected
    var n = 0
    var tick = 0
    val analyzer = Hdr10PlusAnalyzer(csd, 1f) { bytes, time, flags ->
      check(time == n.toLong() && flags == 7)
      check(bytes.contentEquals(wanted[n++]))
    }
    analyzer.clock = { if (tick++ == 0) 0L else 5_000_000_000L }
    (start + frames).forEachIndexed { i, data -> analyzer.offer(data, i.toLong(), 7) }
    analyzer.end()
    check(analyzer.overruns == 1 && n == wanted.size)
    check(analyzer.generated == if (hybrid) 0L else frames.size.toLong())
  }
}

private fun checkTiming() {
  val timing = HdrAnalysisTiming(25f)
  // Four frames of debt at 25 Hz. Doubling playback speed halves the deadline.
  timing.update(6000, 1f)
  check(!timing.late(0, 160_000_000, true))
  timing.reset()
  timing.update(6000, 2f)
  check(timing.late(0, 160_000_000, true))
  timing.reset()
  timing.update(6000, 1f)
  // A decoder taking 200 ms to prime keeps the full cost. It gets a short
  // opportunity to catch up only on a delayed first picture.
  check(!timing.late(0, 200_000_000, false))
  repeat(8) { check(!timing.late(200_000_000, 200_000_000, true)) }
  timing.reset()
  check(!timing.late(0, 200_000_000, false))
  var tripped = false
  repeat(7) { tripped = timing.late(200_000_000, 234_000_000, true) || tripped }
  check(tripped)
  timing.reset()
  // A large buffer cannot give unearned credit.
  check(timing.late(0, 200_000_000, true))
  for (empty in listOf(false, true)) {
    timing.reset()
    timing.update(6000, 1f)
    repeat(80) { check(!timing.late(0, 0, true)) }
    if (empty) timing.update(0, 1f)
    check(timing.late(0, 1_000_000_000, true) == empty)
  }
  // A read stall spends the reserve even when the last sample was large.
  timing.reset()
  timing.update(6000, 1f)
  repeat(80) { check(!timing.late(0, 0, true)) }
  check(timing.late(8_000_000_000, 8_200_000_000, true))
}

private fun checkBlockedInput(csd: ByteArray, frame: ByteArray) {
  val hardware = object : HdrAnalysisDecoder.Auxiliary {
    var attempts = 0
    var polls = 0
    override var inputBlocked = false
    override fun submit(data: ByteArray?, id: Long): Boolean {
      attempts++
      inputBlocked = attempts % 2 == 1
      check(id == if (data == null) 0L else 1L)
      return !inputBlocked
    }
    override fun poll(owner: HdrAnalysisDecoder): ByteArray {
      polls++
      return ByteArray(0)
    }
    override fun release() = Unit
  }
  var count = 0
  val analyzer = Hdr10PlusAnalyzer(csd, 1f, { hardware }) { data, _, _ ->
    check(data.contentEquals(frame))
    count++
  }
  analyzer.offer(frame, 0, 0)
  analyzer.end()
  check(count == 1 && hardware.attempts == 4 && hardware.polls == 4)
}

// Exercise the actual JNI P010 path without pretending a Linux host has a
// phone's hardware codec. The producer supplies a different crop from the
// same synthetic 10-bit pattern. UV is interleaved and left aligned.
private class P010Source(private val w: Int, private val h: Int) : HdrAnalysisDecoder.Auxiliary {
  private val pitch = (w + 128) * 2
  private val strides = IntArray(3) { pitch }
  private val y = ByteBuffer.allocateDirect(pitch * h).order(ByteOrder.LITTLE_ENDIAN)
  private val uv = ByteBuffer.allocateDirect(pitch * h / 2).order(ByteOrder.LITTLE_ENDIAN)
  private var picture = 0L

  init {
    for (i in 0 until y.capacity() / 2) {
      y.putShort(i * 2, ((64 + (i * 31 + i / w) % 877) shl 6).toShort())
    }
    for (i in 0 until uv.capacity() / 2) {
      uv.putShort(i * 2, ((384 + (i * 113 + i / w) % 257) shl 6).toShort())
    }
  }

  override fun submit(data: ByteArray?, id: Long): Boolean {
    check(picture == 0L)
    picture = id
    return true
  }

  override fun poll(owner: HdrAnalysisDecoder): ByteArray? {
    if (picture == 0L) return ByteArray(0)
    val id = picture
    picture = 0L
    val shift = (id % 64).toInt() * 4
    y.position(shift)
    uv.position(shift)
    val c = uv.slice()
    uv.position(shift + 2)
    return owner.measureP010(id, w, h, arrayOf(y.slice(), c, uv.slice()), strides)
  }

  override fun release() = Unit
}

internal fun checkP010Throughput(count: Int) {
  require(count in 1..100000)
  val source = P010Source(3840, 2160)
  val slice = byteArrayOf(0, 0, 0, 1, 38, 1, -128)
  var received = 0
  val analyzer = Hdr10PlusAnalyzer(byteArrayOf(), 24f, { source }) { bytes, time, _ ->
    check(time == received.toLong() && bytes.size > slice.size && bytes[4].toInt() == 78)
    received++
  }
  val start = System.nanoTime()
  repeat(count) { analyzer.offer(slice, it.toLong(), 0) }
  analyzer.end()
  val elapsed = System.nanoTime() - start
  println("P010 JNI measurement only: $received UHD frames, $elapsed ns")
  check(received == count && analyzer.generated == count.toLong() && analyzer.overruns == 0)
  check(elapsed <= count * 850_000_000.0 / 24)
}
