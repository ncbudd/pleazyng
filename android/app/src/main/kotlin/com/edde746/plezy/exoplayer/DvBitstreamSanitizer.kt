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
    const val MIN_T35_BYTES = 7
    const val MIN_MESSAGE_BYTES = MIN_T35_BYTES + 2
    const val BYTE_MASK = 0xff
    const val INITIAL_RBSP_SIZE = 1024
    const val COUNTRY_US = 0xb5
    const val HDR_PROVIDER = 0x3c
    const val HDR_APP_OFFSET = 5
    const val HDR_APP = 4

    const val INITIAL_SCRATCH_SIZE = 256 * 1024
  }

  /** Reusable staging buffer — grown as needed, never shrunk. */
  private var scratch = ByteArray(0)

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
    if (scratch.size < len) scratch = ByteArray(maxOf(len, INITIAL_SCRATCH_SIZE, scratch.size * 2))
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

  private var rbsp = ByteArray(INITIAL_RBSP_SIZE)
  private var cursor = 0

  // Analyze the same registered T.35 messages we remove on native Dolby
  // decoders. Only the private RBSP staging area is changed. This also
  // handles the 0010 oriented code and ignores IDs inside unrelated SEI.
  internal fun hasHdr10Plus(buf: ByteArray, start: Int, end: Int): Boolean {
    if (end - start < MIN_MESSAGE_BYTES) return false
    return compactMessages(unescape(buf, start, end), detectOnly = true) >= 0
  }

  // Examine the complete RBSP before touching the input. A malformed message
  // preserves the original NAL, including earlier valid messages.
  private fun withoutHdr10Plus(buf: ByteArray, start: Int, end: Int): Int {
    if (end - start < MIN_MESSAGE_BYTES) return end
    val kept = compactMessages(unescape(buf, start, end))
    return when {
      kept < 0 -> end
      kept == 0 -> 0
      else -> escape(buf, start, kept)
    }
  }

  private fun unescape(buf: ByteArray, start: Int, end: Int): Int {
    if (rbsp.size < end - start) rbsp = ByteArray(end - start)
    var size = 0
    var zeros = 0
    for (i in start until end) {
      val b = buf[i].toInt() and BYTE_MASK
      if (zeros >= 2 && b == 3) {
        if (i + 1 == end || (buf[i + 1].toInt() and BYTE_MASK) > 3) return 0
        zeros = 0
      } else {
        rbsp[size++] = buf[i]
        zeros = if (b == 0) zeros + 1 else 0
      }
    }
    return size
  }

  private fun readExtended(size: Int): Long {
    var field = 0L
    do {
      if (cursor == size) return -1
      val value = rbsp[cursor++].toInt() and BYTE_MASK
      field += value
    } while (value == BYTE_MASK)
    return field
  }

  private fun isHdrMessage(type: Long, length: Long): Boolean {
    val t35 = type == SEI_PAYLOAD_TYPE_ITU_T_T35.toLong() && length >= MIN_T35_BYTES
    val provider = t35 && rbsp[cursor + 1].toInt() == 0 && rbsp[cursor + 2].toInt() == HDR_PROVIDER
    return provider && rbsp[cursor] == COUNTRY_US.toByte() && rbsp[cursor + HDR_APP_OFFSET].toInt() == HDR_APP
  }

  private fun compactMessages(size: Int, detectOnly: Boolean = false): Int {
    cursor = 0
    var kept = 0
    var removed = false
    // Detection can stop at the first matching message. Removal must
    // validate the rest of the NAL before rewriting the original sample.
    while (cursor < size && !(detectOnly && removed)) {
      val first = cursor
      if (rbsp[cursor] == 0x80.toByte() && (cursor + 1 until size).all { rbsp[it] == 0.toByte() }) break
      val type = readExtended(size)
      val length = readExtended(size)
      if (type < 0 || length < 0 || length > size - cursor) return -1
      val hdr = isHdrMessage(type, length)
      cursor += length.toInt()
      if (hdr) {
        removed = true
      } else {
        System.arraycopy(rbsp, first, rbsp, kept, cursor - first)
        kept += cursor - first
      }
    }
    return if (removed) kept else -1
  }

  private fun escape(buf: ByteArray, start: Int, kept: Int): Int {
    rbsp[kept] = 0x80.toByte()
    var zeros = 0
    var out = start
    for (i in 0..kept) {
      val b = rbsp[i].toInt() and BYTE_MASK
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
