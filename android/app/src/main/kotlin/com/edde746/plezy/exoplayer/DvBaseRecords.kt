package com.edde746.plezy.exoplayer

import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.Format
import androidx.media3.common.util.UnstableApi
import androidx.media3.extractor.ExtractorInput
import androidx.media3.extractor.ForwardingExtractorInput
import java.nio.ByteBuffer

/**
 * Media3 derives dvhe.08.LL from dvcC/dvvC but the level LL cannot
 * identify the compatible base. Retain that separate field per track.
 * A conflicting or unsupported record must never authorize HEVC stripping.
 */
@OptIn(UnstableApi::class)
internal class DvBaseRecords {
  private companion object {
    const val RECORD_SIZE = 24
    const val HEADER = 8
    const val DVCC = 0x64766343
    const val DVVC = 0x64767643
    const val HDR10 = 1
    const val SDR = 2
    const val HLG = 4
    const val PROFILE_BYTE = 2
    const val FLAGS_BYTE = 3
    const val SIGNAL_BYTE = 4
    const val HIGH_NIBBLE = 4
    const val FLAGS_MASK = 7
    const val RPU_AND_BASE = 5
    const val INVALID = 0

    fun record(data: ByteArray, offset: Int): Int {
      if (data[offset].toInt() != 1 ||
        data[offset + PROFILE_BYTE].toInt() ushr 1 != DvFormatRoute.PROFILE_8 ||
        data[offset + FLAGS_BYTE].toInt() and FLAGS_MASK != RPU_AND_BASE
      ) return INVALID
      return when (data[offset + SIGNAL_BYTE].toInt() ushr HIGH_NIBBLE) {
        HDR10 -> C.COLOR_TRANSFER_ST2084
        HLG -> C.COLOR_TRANSFER_HLG
        SDR -> C.COLOR_TRANSFER_SDR
        else -> INVALID
      }
    }

    fun embedded(data: ByteArray): Int? {
      if (data.size != RECORD_SIZE + HEADER) {
        return if (data.size == RECORD_SIZE && data[0].toInt() == 1) record(data, 0) else null
      }
      val box = ByteBuffer.wrap(data)
      val size = box.int
      val type = box.int
      return if (size == data.size && (type == DVCC || type == DVVC)) record(data, HEADER) else null
    }
  }

  private val transfers = mutableMapOf<Int, Int>()

  fun matroska(number: Int, data: ByteArray?) {
    if (data == null) {
      transfers.remove(number)
    } else {
      transfers[number] = if (data.size == RECORD_SIZE) record(data, 0) else INVALID
    }
  }

  fun transfer(format: Format): Int? {
    val tagged = format.colorInfo?.colorTransfer?.takeUnless { it == Format.NO_VALUE }
    if (DvFormatRoute.profile(format.codecs) != DvFormatRoute.PROFILE_8) return tagged
    var signal = format.id?.toIntOrNull()?.let { transfers[it] }
    for (bytes in format.initializationData) {
      val embedded = embedded(bytes) ?: continue
      signal = if (signal == null || signal == embedded) embedded else INVALID
    }
    return when {
      signal == null -> tagged
      signal == INVALID || (tagged != null && tagged != signal) -> null
      else -> signal
    }
  }

  // The MP4 extractors send the track's tkhd ID as Format.id. Their
  // TrackOutput index can differ, especially when there are audio tracks.
  private var trackStart = 0L
  private var trackEnd = 0L
  private var trackId: Int? = null

  fun reset() {
    trackStart = 0
    trackEnd = 0
    trackId = null
    transfers.clear()
  }

  // Observe only complete MP4 atoms already read by the demuxer. No
  // peeking, seeking, payload buffering or searching inside media data.
  fun observe(input: ExtractorInput): ExtractorInput = object : ForwardingExtractorInput(input) {
    override fun readFully(target: ByteArray, offset: Int, length: Int, allowEndOfInput: Boolean): Boolean {
      val ok = super.readFully(target, offset, length, allowEndOfInput)
      if (ok && offset == 0 && length == HEADER) {
        val header = ByteBuffer.wrap(target)
        val size = header.int
        when (header.int) {
          MOOV -> reset()
          TRAK -> {
            trackId = null
            trackStart = position
            trackEnd = if (size >= HEADER) position - HEADER + size else 0
          }
        }
      }
      return ok
    }

    override fun readFully(target: ByteArray, offset: Int, length: Int) {
      super.readFully(target, offset, length)
      if (offset == HEADER && length == target.size - HEADER) {
        if (position <= trackEnd && position - target.size >= trackStart) leaf(ByteBuffer.wrap(target))
      }
    }
  }

  private fun leaf(box: ByteBuffer) {
    if (box.int != box.limit() || box.limit() <= HEADER) return
    when (box.int) {
      TKHD -> {
        val idOffset = when (box.get(HEADER).toInt()) {
          0 -> TKHD_ID
          1 -> TKHD_ID + HEADER
          else -> box.limit()
        }
        trackId = if (idOffset <= box.limit() - Int.SIZE_BYTES) box.getInt(idOffset) else null
        trackId?.let { transfers.remove(it) }
      }
      STSD -> trackId?.let { id ->
        transfers.remove(id)
        sampleRecord(box)?.let { transfers[id] = it }
      }
    }
  }

  // Media3 publishes a track format without the current stsd index. Only
  // infer a shared transfer when all possible descriptions agree. In
  // particular, the initial sample's VUI cannot resolve later conflicts.
  private fun sampleRecord(box: ByteBuffer): Int? {
    val end = box.limit()
    val count = if (end >= ENTRY) box.getInt(ENTRY_COUNT) else 0
    if (count !in 1..(end - ENTRY) / VISUAL_HEADER) return INVALID
    var start = ENTRY
    var common: Int? = null
    var parsed = 0
    while (parsed < count && start <= end - HEADER) {
      val size = box.getInt(start)
      if (size !in VISUAL_HEADER..(end - start) || box.getInt(start + Int.SIZE_BYTES) !in HEVC_ENTRIES) break
      val signal = children(box, start + VISUAL_HEADER, start + size)
      common = sharedTransfer(common, signal, count)
      start += size
      parsed++
    }
    return if (parsed == count && start == end) common else INVALID
  }

  private fun sharedTransfer(previous: Int?, current: Int?, count: Int): Int? = when {
    count == 1 -> current
    current == null || (previous != null && previous != current) -> INVALID
    else -> current
  }

  private fun children(box: ByteBuffer, firstChild: Int, end: Int): Int? {
    var start = firstChild
    var transfer: Int? = null
    while (start <= end - HEADER) {
      val size = box.getInt(start)
      if (size < HEADER || size > end - start) return INVALID
      val child = box.getInt(start + Int.SIZE_BYTES)
      if (child == DVCC || child == DVVC) {
        transfer = if (size == RECORD_SIZE + HEADER && transfer == null) {
          record(box.array(), start + HEADER)
        } else {
          INVALID
        }
      }
      start += size
    }
    return if (start == end) transfer else INVALID
  }
}

private const val MOOV = 0x6d6f6f76
private const val TRAK = 0x7472616b
private const val TKHD = 0x746b6864
private const val STSD = 0x73747364
private const val HVC1 = 0x68766331
private const val HEV1 = 0x68657631
private const val DVHE = 0x64766865
private const val DVH1 = 0x64766831
private val HEVC_ENTRIES = setOf(HVC1, HEV1, DVHE, DVH1)
private const val TKHD_ID = 20
private const val ENTRY_COUNT = 12
private const val ENTRY = 16
private const val VISUAL_HEADER = 8 + 78
