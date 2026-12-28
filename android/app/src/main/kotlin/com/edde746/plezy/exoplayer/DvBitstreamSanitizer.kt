package com.edde746.plezy.exoplayer

import java.nio.ByteBuffer

/**
 * In-place sanitizer for HEVC Annex B buffers carrying both Dolby Vision and HDR10+
 * dynamic metadata. Buggy chipsets (Fire TV 4K Max, MediaTek-based Google TV, ...)
 * crash or black-screen when a native DV codec also receives in-band HDR10+ SEI, so
 * only the metadata the active decode path consumes may be kept:
 *
 * - Native DV codec: strip HDR10+ SEI NALs (types 39/40 with ST 2094-40 payload),
 *   the decoder follows the DV RPU. Port of androidx/media#3085 / Kodi xbmc#24584.
 * - HEVC fallback for a DV format: strip DV RPU/EL NALs (types 62/63) instead,
 *   leaving HDR10+ for the display.
 *
 * Runs on the playback thread against MediaCodec's direct input buffers, where
 * per-byte ByteBuffer accessor calls are far too slow for high-bitrate UHD remuxes
 * (#1313). Each sample is therefore staged through a reusable heap array with a
 * single bulk get, scanned and compacted with array ops, and only the modified tail
 * is written back. Instances are not thread-safe: use one per renderer.
 *
 * Pure JVM (no android/media3 imports) so it stays unit-testable on the host.
 */
class DvBitstreamSanitizer {

  private companion object {
    const val NAL_TYPE_PREFIX_SEI = 39
    const val NAL_TYPE_SUFFIX_SEI = 40
    const val NAL_TYPE_UNSPEC62 = 62 // DV RPU
    const val NAL_TYPE_UNSPEC63 = 63 // DV Enhancement Layer

    const val SEI_PAYLOAD_TYPE_ITU_T_T35 = 4

    const val INITIAL_SCRATCH_SIZE = 256 * 1024
  }

  /** Reusable staging buffer — grown as needed, never shrunk. */
  private var scratch = ByteArray(INITIAL_SCRATCH_SIZE)

  /**
   * Scans `[position, limit)` of [data] for Annex B NAL units and removes the selected
   * metadata NALs by compacting the buffer in place and reducing its limit. The position
   * is left unchanged. Returns the number of NAL units changed or stripped.
   *
   * A sample with no start codes at all is left untouched: it cannot contain the
   * targeted NALs, and emptying it would only confuse the decoder.
   */
  fun sanitize(data: ByteBuffer, stripHdr10PlusSei: Boolean, stripDvRpu: Boolean): Int {
    val startPos = data.position()
    val len = data.limit() - startPos
    if (len == 0) return 0
    if (scratch.size < len) scratch = ByteArray(maxOf(len, scratch.size * 2))
    val buf = scratch
    data.get(buf, 0, len)
    data.position(startPos)

    var writeLen = 0
    var firstModified = -1
    var strippedCount = 0
    var nalStartIndex = -1
    var startCodeLen = 0

    var i = 0
    while (i <= len) {
      // Find next start code or end of buffer.
      val atEnd = i == len
      var foundStartCode = false
      var nextStartCodeLen = 0
      if (!atEnd && i + 2 < len && buf[i].toInt() == 0 && buf[i + 1].toInt() == 0) {
        if (buf[i + 2].toInt() == 1) {
          foundStartCode = true
          nextStartCodeLen = 3
        } else if (buf[i + 2].toInt() == 0 && i + 3 < len && buf[i + 3].toInt() == 1) {
          foundStartCode = true
          nextStartCodeLen = 4
        }
      }

      if (foundStartCode || atEnd) {
        if (nalStartIndex >= 0) {
          // Complete NAL unit (including its start code) from nalStartIndex to i.
          val nalDataStart = nalStartIndex + startCodeLen
          var nalEnd = i
          var strip = false

          if (nalEnd - nalDataStart >= 2) {
            // HEVC NAL header: forbidden_zero_bit(1) + nal_unit_type(6) + nuh_layer_id MSB(1).
            val nalUnitType = (buf[nalDataStart].toInt() and 0x7E) shr 1
            strip = when (nalUnitType) {
              NAL_TYPE_UNSPEC62, NAL_TYPE_UNSPEC63 -> stripDvRpu
              NAL_TYPE_PREFIX_SEI, NAL_TYPE_SUFFIX_SEI -> {
                if (stripHdr10PlusSei) {
                  val end = withoutHdr10Plus(buf, nalDataStart + 2, nalEnd)
                  if (end != nalEnd && firstModified < 0) firstModified = writeLen
                  if (end in 1 until nalEnd) strippedCount++
                  nalEnd = end
                }
                nalEnd == 0
              }
              else -> false
            }
          }

          if (strip) {
            strippedCount++
            if (firstModified < 0) firstModified = writeLen
          } else {
            if (writeLen != nalStartIndex) {
              // Also reached with zero strips when bytes precede the first start code.
              if (firstModified < 0) firstModified = writeLen
              System.arraycopy(buf, nalStartIndex, buf, writeLen, nalEnd - nalStartIndex)
            }
            writeLen += nalEnd - nalStartIndex
          }
        }
        nalStartIndex = i
        startCodeLen = nextStartCodeLen
        i += if (nextStartCodeLen > 0) nextStartCodeLen else 1
      } else {
        i++
      }
    }

    if (writeLen == len || firstModified < 0) return 0

    // Bytes before firstModified are byte-identical to the buffer; write back only the tail.
    data.position(startPos + firstModified)
    data.put(buf, firstModified, writeLen - firstModified)
    data.limit(startPos + writeLen)
    data.position(startPos)
    return strippedCount
  }

  private var rbsp = ByteArray(1024)

  // Examine the complete RBSP before touching the input. A malformed message
  // preserves the original NAL, including earlier valid messages.
  private fun withoutHdr10Plus(buf: ByteArray, start: Int, end: Int): Int {
    if (end - start < 9) return end
    if (rbsp.size < end - start) rbsp = ByteArray(end - start)
    var size = 0
    var zeros = 0
    for (i in start until end) {
      val b = buf[i].toInt() and 255
      if (zeros >= 2 && b == 3) {
        if (i + 1 == end || (buf[i + 1].toInt() and 255) > 3) return end
        zeros = 0
        continue
      }
      rbsp[size++] = buf[i]
      zeros = if (b == 0) zeros + 1 else 0
    }
    var pos = 0
    var kept = 0
    var removed = false
    while (pos < size) {
      val first = pos
      if (rbsp[pos] == 0x80.toByte() && (pos + 1 until size).all { rbsp[it] == 0.toByte() }) break
      var type = 0L
      var length = 0L
      do {
        if (pos == size) return end
        val value = rbsp[pos++].toInt() and 255
        type += value
      } while (value == 255)
      do {
        if (pos == size) return end
        val value = rbsp[pos++].toInt() and 255
        length += value
      } while (value == 255)
      if (length > size - pos) return end
      val hdr = type == SEI_PAYLOAD_TYPE_ITU_T_T35.toLong() && length >= 7 &&
        rbsp[pos] == 0xb5.toByte() && rbsp[pos + 1].toInt() == 0 &&
        rbsp[pos + 2].toInt() == 0x3c && rbsp[pos + 5].toInt() == 4
      pos += length.toInt()
      if (hdr) {
        removed = true
      } else {
        System.arraycopy(rbsp, first, rbsp, kept, pos - first)
        kept += pos - first
      }
    }
    if (!removed) return end
    if (kept == 0) return 0
    // Removing a whole SEI message frees at least nine bytes, enough for
    // rbsp_trailing_bits and an emulation-prevention byte at the new join.
    rbsp[kept++] = 0x80.toByte()
    zeros = 0
    var out = start
    for (i in 0 until kept) {
      val b = rbsp[i].toInt() and 255
      if (zeros == 2 && b <= 3) {
        buf[out++] = 3
        zeros = 0
      }
      buf[out++] = rbsp[i]
      zeros = if (b == 0) zeros + 1 else 0
    }
    return out
  }
}
