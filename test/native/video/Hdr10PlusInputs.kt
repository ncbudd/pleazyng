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
  val region = HdrAnalysisDecoder.Region(2, 2)
  val sei = checkNotNull(decoder.measureP010(77L, region, buffers, strides))
  check(ByteBuffer.wrap(sei).long == 77L)
  check(sei[8].toInt() == 78 && sei[9].toInt() == 1 && sei[10].toInt() == 4)
  val uvPair = ByteBuffer.allocateDirect(12)
  uvPair.position(5)
  uvPair.put(uv.duplicate())
  uvPair.limit(9)
  uvPair.position(5)
  val two = arrayOf(y, uvPair)
  val uvPitch = intArrayOf(8, 4)
  check(sei.contentEquals(decoder.measureP010(77L, region, two, uvPitch)))
  check(uvPair.position() == 5 && uvPair.limit() == 9)
  uvPair.limit(8)
  check(decoder.measureP010(77L, region, two, uvPitch) == null)
  check(decoder.measureP010(77L, region, two, strides) == null)
  check(decoder.measureP010(77L, region, buffers, intArrayOf(2, 4, 4)) == null)
  val paddedY = ByteBuffer.allocateDirect(34)
  val paddedUv = ByteBuffer.allocateDirect(18)
  paddedY.position(22)
  paddedY.put(y.duplicate().apply { limit(12) })
  paddedUv.position(14)
  paddedUv.put(uv.duplicate())
  paddedY.position(2)
  paddedUv.position(2)
  val cropped = arrayOf(paddedY, paddedUv, paddedUv.duplicate().apply { position(4) })
  val pitch = intArrayOf(8, 8, 8)
  check(sei.contentEquals(decoder.measureP010(77, region.copy(left = 2, top = 2), cropped, pitch)))
  check(paddedY.position() == 2 && paddedUv.position() == 2)
  check(decoder.measureP010(77, region.copy(left = 1, top = 2), cropped, pitch) == null)
  check(decoder.measureP010(77, region.copy(left = 4, top = 2), cropped, pitch) == null)
  paddedY.limit(33)
  check(decoder.measureP010(77, region.copy(left = 2, top = 2), cropped, pitch) == null)
  checkLinearBuffer(decoder, y, uv, region, sei)
  buffers[0] = ByteBuffer.allocateDirect(11)
  check(decoder.measureP010(77L, region, buffers, strides) == null)
  buffers[0] = ByteBuffer.allocate(16)
  check(decoder.measureP010(77L, region, buffers, strides) == null)
}

private fun checkLinearBuffer(
  decoder: HdrAnalysisDecoder,
  y: ByteBuffer,
  uv: ByteBuffer,
  region: HdrAnalysisDecoder.Region,
  sei: ByteArray
) {
  // A codec with no Image may expose exactly one P010 ByteBuffer. Check
  // real JNI output against the independent planar view, including padding.
  val raw = ByteBuffer.allocateDirect(72)
  raw.position(20)
  raw.put(y.duplicate().apply { limit(12) })
  raw.position(60)
  raw.put(uv.duplicate())
  raw.rewind()
  val visible = region.copy(left = 2, top = 2)
  val layout = HdrAnalysisDecoder.LinearP010(4, 4, 8, 6)
  check(sei.contentEquals(layout.measure(decoder, 77, visible, raw.asReadOnlyBuffer())))
  check(decoder.provider == "MediaCodec P010 buffer")
  check(raw.position() == 0 && raw.limit() == 72)
  for (bad in listOf(layout.copy(rows = 0), layout.copy(pitch = 4), layout.copy(pitch = Int.MAX_VALUE),
    layout.copy(codedHeight = 3), layout.copy(rows = Int.MAX_VALUE), layout.copy(codedWidth = 6))) {
    check(bad.planes(raw, visible) == null)
  }
  check(layout.planes(raw, visible.copy(left = 1)) == null)
  check(layout.planes(raw, visible.copy(top = 4)) == null)
  check(layout.planes(ByteBuffer.allocate(72), visible) == null)
  check(layout.planes(ByteBuffer.allocateDirect(74), visible) == null)
  raw.position(1)
  check(layout.planes(raw, visible) == null)
  raw.rewind()
  raw.limit(71)
  check(layout.planes(raw, visible) == null)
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

private class BrokenImageDecoder(
  private val failAtEnd: Boolean = false,
  override val replacement: (() -> HdrAnalysisDecoder.Auxiliary?)? = null
) : HdrAnalysisDecoder.Auxiliary {
  private var count = 0
  var released = false
  override fun submit(data: ByteArray?, id: Long): Boolean {
    if (failAtEnd && data == null) {
      check(id == 0L)
      return false
    }
    val start = ByteBuffer.wrap(checkNotNull(data)).int
    check(start == 1 || start ushr Byte.SIZE_BITS == 1) { "Expected a three- or four-byte HEVC start code" }
    check(id == (++count).toLong())
    return true
  }

  override fun poll(owner: HdrAnalysisDecoder): ByteArray? = if (failAtEnd || count < 3) ByteArray(0) else null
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
  if (System.getenv("HDR10PLUS_OPEN_GOP") == "1") checkOpenGop(csd, frames, expected)
  checkBlockedInput(csd, frames.first())
  checkHardwareReplay(csd, frames, expected)
  checkMidstreamLoss(csd, frames, expected)
  checkAuthoredSei()
  checkAccessUnits()
  checkTiming()
  checkRates()
  checkRestart()
  checkBufferedRetry()
  checkPrebuffer()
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
  // The two cooldown pictures and a non-IRAP must pass untouched.
  val leading = listOf(frames[0], frames[1], frames[2],
    byteArrayOf(0, 0, 1, 2, 1, -128))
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

// Test a real open GOP, including the second CRA. Only the RASLs after
// the restart have missing references. Subsequent RASLs generate normally.
private fun checkOpenGop(csd: ByteArray, frames: List<ByteArray>, expected: List<ByteArray>) {
  val types = frames.map { packet ->
    val data = ByteBuffer.wrap(packet.asLengths())
    var type = 63
    while (data.hasRemaining() && type >= 32) {
      val size = data.int
      type = (data.get(data.position()).toInt() and 126) shr 1
      data.position(data.position() + size)
    }
    type
  }
  val cra = types.indexOf(21)
  check(cra >= 3 && types.lastIndexOf(21) > cra)
  val rasl = (cra + 1 until types.size).takeWhile { types[it] in 8..9 }
  check(rasl.isNotEmpty())
  for (seek in listOf(false, true)) {
    val first = if (seek) cra else 0
    var n = first
    val analyzer = Hdr10PlusAnalyzer(csd, 1f) { bytes, time, _ ->
      val want = if (n < cra || n in rasl) frames[n] else expected[n]
      check(time == n.toLong() && bytes.contentEquals(want)) { "CRA recovery mismatch at $n" }
      n++
    }
    var tick = 0
    if (!seek) analyzer.clock = { if (tick++ == 0) 0L else 5_000_000_000L }
    for (i in first until frames.size) analyzer.offer(frames[i], i.toLong(), 0)
    analyzer.end()
    check(n == frames.size && analyzer.generated == (n - cra - rasl.size).toLong())
    check(analyzer.overruns == if (seek) 0 else 1)
  }
  println("Recovered after overrun and seek at CRA $cra, preserved ${rasl.size} leading pictures")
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
  // Four cheap frame-thread submissions followed by a 190 ms batch wait
  // cost 230 ms total against 170 ms. The next three periods cost 34 ms
  // each. Dropping unused submission time used to trip on picture eight.
  for (stall in listOf(false, true)) {
    timing.reset()
    timing.update(0, 1f)
    repeat(4) { check(!timing.late(it * 10_000_000L, (it + 1) * 10_000_000L, false)) }
    val start = if (stall) 1_040_000_000L else 40_000_000L
    check(!timing.late(start, start + 190_000_000, true))
    var over = false
    repeat(3) {
      val time = start + 190_000_000 + it * 34_000_000L
      over = timing.late(time, time + 34_000_000, true) || over
    }
    check(over == stall)
  }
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
  // Six submissions per buffer reading. Normal pacing waits do not
  // consume the same headroom twice with two seconds still queued.
  timing.reset()
  repeat(60) { i ->
    if (i % 6 == 0) timing.update(2000, 1f, playing = true)
    val start = i * 40_000_000L
    check(!timing.late(start, start + 20_000_000L, true))
  }
  check(!timing.late(2_400_000_000L, 2_800_000_000L, true))
  timing.update(0, 1f, playing = true)
  check(timing.late(2_800_000_000L, 3_200_000_000L, true))
}

private fun checkRates() {
  val film = HdrAnalysisTiming(-1f)
  check(film.fps == 30f)
  film.updateRate(23.976f)
  film.update(0, 1f, true, Float.NaN)
  check(film.fps == 23.976f && !film.late(0, 160_000_000L, true))
  film.reset()
  film.update(0, 1f, true, 59.94f)
  check(film.fps == 59.94f && film.late(0, 160_000_000L, true))
  film.update(0, 1f, true, 30000f)
  check(film.fps == 59.94f)
  val explicit = HdrAnalysisTiming(25f)
  explicit.updateRate(24f)
  explicit.update(0, 1f, true, 60f)
  check(explicit.fps == 25f)
}

private fun checkRestart() {
  for (empty in listOf(false, true)) {
    val timing = HdrAnalysisTiming(25f)
    timing.update(2000, 1f, playing = true)
    check(timing.late(0, 300_000_000L, true))
    check(!timing.canRetry(300_000_000L))
    repeat(50) { i ->
      val t = 300_000_000L + i * 40_000_000L
      if (i % 5 == 0) timing.update(2000, 1f, playing = true)
      timing.late(t, t + 100_000L, true)
    }
    check(timing.canRetry(2_300_000_000L))
    check(!timing.canRetry(3_300_000_000L))
    timing.update(2000, 1f, playing = false)
    check(!timing.canRetry(2_300_000_000L))
    timing.update(200, 1f, playing = true)
    check(!timing.canRetry(2_300_000_000L))
    timing.update(2000, 1f, playing = true)
    timing.restart()
    repeat(4) { check(!timing.late(2_300_000_000L, 2_300_000_000L, false)) }
    if (empty) timing.update(0, 1f, playing = true)
    check(timing.late(2_300_000_000L, 2_800_000_000L, true) == empty)
  }
}

private fun checkPrebuffer() {
  val timing = HdrAnalysisTiming(25f)
  timing.prebuffer(1000)
  check(!timing.late(0, 400_000_000L, false))
  repeat(24) { i ->
    val t = 400_000_000L + i * 16_000_000L
    check(!timing.late(t, t + 16_000_000L, true))
  }
  check(timing.caughtUp)
  timing.reset()
  timing.prebuffer(1000)
  check(timing.late(0, 851_000_000L, false))
  timing.reset()
  timing.prebuffer(1000)
  timing.update(200, 1f, playing = true)
  check(timing.late(0, 400_000_000L, false))
  timing.prebuffer(1000)
  timing.reset()
  check(timing.late(0, 400_000_000L, false))
}

private fun checkAccessUnits() {
  val first = byteArrayOf(0, 0, 1, 38, 1, -128)
  val continuation = byteArrayOf(0, 0, 1, 38, 1, 64)
  val cases = listOf(
    first + continuation to true,
    continuation to false,
    first + first to false,
    first.copyOf(5) to false,
    first + continuation.copyOf(5) + byteArrayOf(0, 0, 1, 70, 1, -128) to false,
    first + continuation.copyOf(5) + byteArrayOf(0, 0, 0, 1, 70, 1, -128) to false,
    first.copyOf().apply { this[3] = 39 } to false,
    first.copyOf().apply { this[4] = 9 } to false
  )
  for ((accessUnit, valid) in cases) for (lengths in listOf(false, true)) {
    val raw = if (lengths) accessUnit.asLengths() else accessUnit
    val original = raw.copyOf()
    var count = 0
    val analyzer = Hdr10PlusAnalyzer(byteArrayOf(), 1f, { P010Source(16, 16) }) { bytes, _, _ ->
      if (valid) check(bytes.size > raw.size) else check(bytes.contentEquals(original))
      count++
    }
    analyzer.offer(raw, 0L, 0, lengthPrefixed = lengths)
    analyzer.end()
    check(original.contentEquals(raw) && count == 1 && analyzer.generated == (if (valid) 1L else 0L))
  }
}

private fun checkAuthoredSei() {
  val vcl = byteArrayOf(0, 0, 0, 1, 38, 1, -128)
  val standard = byteArrayOf(-75, 0, 60, 0, 1, 4, 1)
  val alternate = byteArrayOf(-75, 0, 60, 0, 16, 4, 1)
  val prefix = byteArrayOf(0, 0, 1, 78, 1)
  val suffix = byteArrayOf(0, 0, 1, 80, 1)
  val registered = byteArrayOf(4, 7)
  val unrelated = byteArrayOf(5, 23) + ByteArray(16) { 42 } + standard
  val end = byteArrayOf(-128)
  fun checkSample(sample: ByteArray, authored: Boolean) {
    val original = sample.copyOf()
    var count = 0
    val analyzer = Hdr10PlusAnalyzer(byteArrayOf(), 1f, { P010Source(16, 16) }) { bytes, _, _ ->
      if (authored) check(bytes.contentEquals(original)) else check(bytes.size > original.size)
      count++
    }
    analyzer.offer(sample, 0L, 0)
    analyzer.end()
    check(count == 1 && sample.contentEquals(original))
    check(analyzer.generated == if (authored) 0L else 1L)
  }
  checkSample(prefix + registered + standard + end + vcl, true)
  checkSample(vcl + suffix + registered + alternate + end, true)
  checkSample(prefix + registered + standard + byteArrayOf(4, 77) + end + vcl, true)
  checkSample(prefix + unrelated + registered + alternate + end + vcl, true)
  checkSample(prefix + unrelated + end + vcl, false)
}

// After a valid P010 measurement simulate a runtime image failure, a
// stalled decoder filling the entire queue, and an authored hybrid stream.
// No previously emitted frame can be replayed to get software references.
private fun checkMidstreamLoss(csd: ByteArray, frames: List<ByteArray>, expected: List<ByteArray>) {
  for (scenario in listOf("image", "stall", "authored")) {
    val hardware = object : HdrAnalysisDecoder.Auxiliary {
      val first = P010Source(16, 16)
      var failed = false
      var released = false
      override fun submit(data: ByteArray?, id: Long): Boolean {
        check(!released && data != null)
        failed = id > 1
        return failed || first.submit(data, id)
      }
      override fun poll(owner: HdrAnalysisDecoder): ByteArray? = when {
        !failed -> first.poll(owner)
        scenario == "stall" -> ByteArray(0)
        else -> null
      }
      override fun release() {
        check(!released)
        released = true
      }
    }
    val ordinary = byteArrayOf(0, 0, 1, 2, 1, -128)
    val middle = List(if (scenario == "stall") 17 else 2) { ordinary } +
      if (scenario == "authored") listOf(expected[1]) else emptyList()
    var received = 0
    var opened = 0
    val tail = if (scenario == "authored") frames else expected
    val analyzer = Hdr10PlusAnalyzer(csd, 1f, {
      opened++
      hardware
    }) { bytes, pts, flags ->
      check(pts == received.toLong() && flags == 23)
      when {
        received == 0 -> check(bytes.size > frames.first().size)
        received <= middle.size -> check(bytes.contentEquals(middle[received - 1]))
        else -> check(bytes.contentEquals(tail[received - middle.size - 1]))
      }
      received++
    }
    (listOf(frames.first()) + middle + frames).forEachIndexed { i, data ->
      analyzer.offer(data, i.toLong(), 23)
    }
    analyzer.end()
    check(received == middle.size + frames.size + 1 && opened == 1 && hardware.released)
    check(analyzer.generated == if (scenario == "authored") 1L else 1L + frames.size)
    if (scenario != "authored") check(analyzer.provider == "FFmpeg")
  }
  println("Checked midstream P010 failure, stalled queue, IRAP recovery and authored passthrough")
}

private fun checkHardwareReplay(csd: ByteArray, frames: List<ByteArray>, expected: List<ByteArray>) {
  for ((usable, end) in listOf(true to false, false to false, true to true, false to true)) {
    val samples = (if (end) frames.take(3) else frames).map { frame ->
      // Encoders differ on the optional zero before an Annex B start code.
      // Exercise the short form even on hosts that only emit long prefixes.
      if (usable && ByteBuffer.wrap(frame).int == 1) frame.copyOfRange(1, frame.size) else frame
    }
    lateinit var first: BrokenImageDecoder
    val failed = BrokenImageDecoder(end) { error("decoder retries must be bounded") }
    var openings = 0
    first = BrokenImageDecoder(end) {
      check(first.released && ++openings == 1)
      if (usable) P010Source(32, 16) else failed
    }
    var count = 0
    val analyzer = Hdr10PlusAnalyzer(csd, 1f, { first }) { bytes, time, flags ->
      check(time == count.toLong() && flags == 9)
      if (usable) check(bytes.size > samples[count].size) else check(bytes.contentEquals(expected[count]))
      count++
    }
    samples.forEachIndexed { i, data -> analyzer.offer(data, i.toLong(), 9) }
    analyzer.end()
    check(analyzer.provider == if (usable) "MediaCodec P010" else "FFmpeg")
    check(openings == 1 && failed.released == !usable)
    check(count == samples.size && analyzer.generated == count.toLong())
  }
  println("Checked replacement P010 codec and bounded replay through end of stream")
}

private fun checkBlockedInput(csd: ByteArray, frame: ByteArray) {
  val hardware = object : HdrAnalysisDecoder.Auxiliary {
    var attempts = 0
    var polls = 0
    override var inputBlocked = false
    override fun submit(data: ByteArray?, id: Long): Boolean {
      attempts++
      inputBlocked = attempts % 3 != 0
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
  check(count == 1 && hardware.attempts == 6 && hardware.polls == 6)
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
    return owner.measureP010(id, HdrAnalysisDecoder.Region(w, h), arrayOf(y.slice(), c, uv.slice()), strides)
  }

  override fun release() = Unit
}

// Three forced stalls grow the normal cooldown to eight seconds. Only an
// active player with paid-off debt may retry at the earlier four-second IRAP.
private fun checkBufferedRetry() {
  val idr = byteArrayOf(0, 0, 0, 1, 38, 1, -128)
  val ordinary = byteArrayOf(0, 0, 0, 1, 2, 1, -128)
  var emitted = 0L
  var submitted = 0L
  val analyzer = Hdr10PlusAnalyzer(byteArrayOf(), 24f, { P010Source(16, 16) }) { _, pts, _ ->
    check(pts == emitted++)
  }
  var now = 0L
  var duration = 0L
  var end = false
  analyzer.clock = {
    if (end) now += duration
    end = !end
    now
  }
  fun offer(stall: Boolean = false, playing: Boolean = true, slice: ByteArray = idr) {
    duration = if (stall) 2_000_000_000L else 1_000_000L
    analyzer.timing.update(2000, 1f, playing)
    analyzer.offer(slice, submitted++, 0)
    check(!end)
  }
  for ((i, seconds) in listOf(2, 4, 4).withIndex()) {
    offer(stall = true)
    check(analyzer.overruns == i + 1)
    repeat(seconds * 24) { offer() }
    check(analyzer.generated == i + 1L)
  }
  offer(playing = false)
  offer(slice = ordinary)
  check(analyzer.generated == 3L)
  offer()
  check(analyzer.generated == 4L && analyzer.overruns == 3)
  analyzer.end()
  check(emitted == submitted)
}

internal fun checkP010Throughput(count: Int) {
  require(count in 1..100000)
  val source = P010Source(3840, 2160)
  val slice = byteArrayOf(0, 0, 0, 1, 38, 1, -128)
  var received = 0
  val analyzer = Hdr10PlusAnalyzer(byteArrayOf(), 24f, { source }) { bytes, time, _ ->
    check(time == received.toLong())
    if (bytes.size == slice.size) {
      check(bytes.contentEquals(slice))
    } else {
      check(bytes.size > slice.size && bytes[4].toInt() == 78)
    }
    received++
  }
  val start = System.nanoTime()
  repeat(count) { analyzer.offer(slice, it.toLong(), 0) }
  analyzer.end()
  val elapsed = System.nanoTime() - start
  println("P010 JNI measurement only: ${analyzer.generated}/$received UHD frames, " +
    "${analyzer.overruns} budget trips, $elapsed ns")
  check(received == count && analyzer.generated == count.toLong() && analyzer.overruns == 0)
  check(elapsed <= count * 850_000_000.0 / 24)
}
