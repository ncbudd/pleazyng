// SPDX-License-Identifier: GPL-3.0-or-later
import com.edde746.plezy.exoplayer.Hdr10PlusAnalyzer
import java.io.File

// Host JNI harness. clip.csv holds FFprobe packet size,position in decode order.
fun main() {
  val clip = File("clip.hevc").readBytes()
  val frames = File("clip.csv").readLines().map { line ->
    val (size, start) = line.split(',').map { it.toInt() }
    clip.copyOfRange(start, start + size)
  }
  // VPS, SPS, PPS precede the x265 encoder's prefix SEI.
  val offset = (0 until clip.size - 4).first { i ->
    clip[i].toInt() == 0 && clip[i + 1].toInt() == 0 && clip[i + 2].toInt() == 1 && clip[i + 3].toInt() == 78
  }
  val csd = clip.copyOfRange(7, offset)
  val output = mutableListOf<ByteArray>()
  val analyzer = Hdr10PlusAnalyzer(csd, 1f) { bytes, time, flags ->
    check(time == output.size.toLong() * 99 && flags == 0)
    output.add(bytes)
  }
  frames.take(2).forEachIndexed { index, data -> analyzer.offer(data, -index.toLong()-1, 0) }
  analyzer.discard()
  frames.forEachIndexed { index, data -> analyzer.offer(data, index.toLong()*99, 0) }
  analyzer.end()
  check(output.size == frames.size && analyzer.generated == frames.size.toLong()) {
    "Generated " + analyzer.generated + " for " + frames.size + " pictures"
  }
  File("result.hevc").outputStream().use { stream -> output.forEach { stream.write(it) } }
  var count = 0
  val hybrid = Hdr10PlusAnalyzer(csd, 1f) { bytes, _, _ -> check(bytes.contentEquals(output[count++])) }
  output.forEachIndexed { index, data -> hybrid.offer(data, index.toLong(), 0) }
  hybrid.end()
  check(count == frames.size && hybrid.generated == 0L)
  println("Generated and kept in decode order, then preserved on hybrid replay: " + count)
}
