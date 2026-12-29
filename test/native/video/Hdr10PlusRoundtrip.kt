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

// Host JNI harness. clip.csv holds FFprobe packet size,position in decode order.
fun main(args: Array<String>) {
  val fps = args.firstOrNull()?.toFloat() ?: 1f
  require(fps in 1f..120f)
  val clip = File("clip.hevc").readBytes()
  val frames = File("clip.csv").readLines().map { line ->
    val (size, start) = line.split(',').map { it.toInt() }
    clip.copyOfRange(start, start + size)
  }
  val csd = clip.copyOfRange(clip.prefix(32), clip.prefix(39))
  val output = mutableListOf<ByteArray>()
  val analyzer = Hdr10PlusAnalyzer(csd, fps) { bytes, time, flags ->
    // A low-delay stream can emit pictures before the simulated seek.
    if (time < 0) return@Hdr10PlusAnalyzer
    check(time == output.size.toLong() * 99 && flags == 0)
    output.add(bytes)
  }
  if (args.isEmpty()) {
    frames.take(2).forEachIndexed { index, data -> analyzer.offer(data, -index.toLong()-1, 0) }
    analyzer.discard()
  }
  val beforeSeek = analyzer.generated
  val startNs = System.nanoTime()
  frames.forEachIndexed { index, data -> analyzer.offer(data, index.toLong()*99, 0) }
  analyzer.end()
  val elapsedNs = System.nanoTime() - startNs
  val inserted = analyzer.generated - beforeSeek
  check(output.size == frames.size)
  File("result.hevc").outputStream().use { stream -> output.forEach { stream.write(it) } }
  println("Generated $inserted for ${frames.size} pictures in $elapsedNs ns at $fps fps budget")
  if (args.isNotEmpty()) return
  check(inserted == frames.size.toLong())
  checkInputs(csd, frames, output)
  var count = 0
  val hybrid = Hdr10PlusAnalyzer(csd, 1f) { bytes, _, _ -> check(bytes.contentEquals(output[count++])) }
  output.forEachIndexed { index, data -> hybrid.offer(data, index.toLong(), 0) }
  hybrid.end()
  check(count == frames.size && hybrid.generated == 0L)
  println("Generated and kept in decode order, then preserved on hybrid replay: " + count)
}
