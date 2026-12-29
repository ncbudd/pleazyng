// SPDX-License-Identifier: GPL-3.0-or-later
import com.edde746.plezy.exoplayer.Hdr10PlusAnalyzer
import java.io.File

// The access unit delimiter before the parameter sets is optional.
private fun ByteArray.prefix(type: Int): Int {
  val marker = (0 until size - 4).first { i ->
    this[i].toInt() == 0 && this[i + 1].toInt() == 0 && this[i + 2].toInt() == 1 &&
      this[i + 3].toInt() == (type shl 1)
  }
  return if (marker > 0 && this[marker - 1].toInt() == 0) marker - 1 else marker
}

private fun timing(args: Array<String>): Pair<Float, Int> {
  val fps = args.firstOrNull()?.toFloat() ?: 1f
  val repeats = args.getOrNull(1)?.toInt() ?: 1
  require(fps in 1f..120f && repeats in 1..10000)
  return Pair(fps, repeats)
}

// Host JNI harness. clip.csv holds FFprobe packet size,position in decode order.
fun main(args: Array<String>) {
  if (args.firstOrNull() == "p010") return checkP010Throughput(args[1].toInt())
  checkStream(args)
}

private fun Hdr10PlusAnalyzer.checkPacket(data: ByteArray, sample: Long) {
  val prior = overruns
  offer(data, sample * 99, 0)
  if (overruns != prior) println("Budget trip at input $sample, generated $generated")
}

private fun strict(repeats: Int) = repeats > 1 || System.getenv("HDR10PLUS_STRICT") == "1"

private fun checkStream(args: Array<String>) {
  val (fps, repeats) = timing(args)
  val clip = File("clip.hevc").readBytes()
  val frames = File("clip.csv").readLines().map { line ->
    val (size, start) = line.split(',').map { it.toInt() }
    clip.copyOfRange(start, start + size)
  }
  val csd = clip.copyOfRange(clip.prefix(32), clip.prefix(39))
  require(frames.isNotEmpty())
  val output = mutableListOf<ByteArray>()
  var received = 0
  val converted = arrayOfNulls<ByteArray>(frames.size)
  val analyzer = Hdr10PlusAnalyzer(csd, fps) { bytes, time, flags ->
    // A low-delay stream can emit pictures before the simulated seek.
    if (time < 0) return@Hdr10PlusAnalyzer
    check(time == received.toLong() * 99 && flags == 0)
    // Retain a single cycle on long runs. Check the other cycles in place.
    if (received < frames.size) output.add(bytes)
    val pos = received % frames.size
    if (bytes !== frames[pos]) {
      if (converted[pos] == null) converted[pos] = bytes
      check(bytes.contentEquals(converted[pos]))
    }
    received++
  }
  if (args.isEmpty()) {
    frames.take(2).forEachIndexed { index, data -> analyzer.offer(data, -index.toLong()-1, 0) }
    analyzer.discard()
  }
  val beforeSeek = analyzer.generated
  val startNs = System.nanoTime()
  repeat(repeats) { cycle ->
    frames.forEachIndexed { index, data ->
      if (repeats > 1) {
        val playedMs = (System.nanoTime() - startNs) / 1_000_000
        val queuedMs = (received * 1000.0 / fps).toLong() - playedMs
        analyzer.timing.update(queuedMs, 1f)
      }
      analyzer.checkPacket(data, cycle.toLong() * frames.size + index)
    }
  }
  analyzer.end()
  val elapsedNs = System.nanoTime() - startNs
  val inserted = analyzer.generated - beforeSeek
  check(output.size == frames.size && received == frames.size * repeats)
  File("result.hevc").outputStream().use { stream -> output.forEach { stream.write(it) } }
  println("Generated $inserted for $received pictures in $elapsedNs ns at $fps fps budget, " +
    "${analyzer.overruns} budget trips")
  if (args.isNotEmpty() && strict(repeats)) {
    check(analyzer.overruns == 0)
    check(inserted == received.toLong())
    check(elapsedNs <= received * 850_000_000.0 / fps)
  }
  if (args.isNotEmpty()) return
  check(inserted == frames.size.toLong())
  checkReplay(csd, frames, output)
}

private fun checkReplay(csd: ByteArray, frames: List<ByteArray>, output: List<ByteArray>) {
  checkInputs(csd, frames, output)
  var count = 0
  val hybrid = Hdr10PlusAnalyzer(csd, 1f) { bytes, _, _ -> check(bytes.contentEquals(output[count++])) }
  output.forEachIndexed { index, data -> hybrid.offer(data, index.toLong(), 0) }
  hybrid.end()
  check(count == frames.size && hybrid.generated == 0L)
  println("Generated and kept in decode order, then preserved on hybrid replay: " + count)
}
