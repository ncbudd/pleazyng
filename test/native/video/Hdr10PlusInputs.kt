// SPDX-License-Identifier: GPL-3.0-or-later
import com.edde746.plezy.exoplayer.Hdr10PlusAnalyzer
import com.edde746.plezy.exoplayer.HdrAnalysisDecoder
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
