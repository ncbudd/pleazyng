package com.edde746.plezy.exoplayer

import android.util.Log
import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.ColorInfo
import androidx.media3.common.Format
import androidx.media3.common.MimeTypes
import androidx.media3.common.ParserException
import androidx.media3.common.util.UnstableApi
import androidx.media3.extractor.TrackOutput

/**
 * TrackOutput wrapper that processes DV Profile 7 and compatible Profile 8 samples based on conversion mode:
 *
 * - DV81: Convert RPU NALs via libdovi mode 2 to Profile 8.1, present as
 *   video/dolby-vision with dvhe.08.XX codec string. Conversion failures drop
 *   that RPU instead of forwarding Profile 7 metadata into a Profile 8.1 stream.
 * - HEVC_STRIP: Strip DV RPU/EL NALs, present as plain video/hevc.
 *
 * Two modes of NAL framing (auto-detected):
 * - Annex B (MKV path): MatroskaExtractor outputs 00 00 00 01 start codes
 * - Length-prefixed (MP4 path): Mp4Extractor outputs 4-byte big-endian lengths
 *
 * NAL processing:
 * - Type 62 (UNSPEC62): DV RPU → convert (DV81) or strip (HEVC_STRIP)
 * - Type 63 (UNSPEC63): DV Enhancement Layer → strip
 * - All other NALs: pass through unchanged, matching Kodi's compatibility path
 *
 * All buffers are reused across samples to minimize GC pressure on the hot path.
 */
@OptIn(UnstableApi::class)
class DoviConvertingTrackOutput(
  delegate: TrackOutput,
  dvMode: DvConversionMode = DvConversionMode.HEVC_STRIP,
  private val emitLog: ((String, String, String) -> Unit)? = null
) : BufferedTransformingTrackOutput(delegate, INITIAL_BUFFER_SIZE) {

  companion object {
    private const val TEMPORAL_ID_MASK = 7
    private const val TAG = "DoviConvertTrack"
    private const val LIBDOVI_MODE_TO_81 = 2
    private const val INITIAL_BUFFER_SIZE = 16 * 1024
    private const val MAX_CONVERTED_RPU_SIZE = 16 * 1024
    private val ANNEX_B_START_CODE = byteArrayOf(0, 0, 0, 1)
  }

  @Volatile internal var formatId: String? = null
    private set
  private val requestedMode = dvMode
  internal var autoRoute: DvFormatRoute? = null

  @Volatile internal var dvMode = requestedMode
    private set

  @Volatile internal var retry: DvRetry? = null
    private set

  @Volatile var conversionActive = false
    private set
  var strippedNalCount = 0L
    private set
  var strippedRpuNalCount = 0L
    private set
  var strippedElNalCount = 0L
    private set
  var strippedInitNalCount = 0L
    private set
  var convertedRpuCount = 0L
    private set
  var rpuConversionFailureCount = 0L
    private set
  var rpuOutputTooSmallCount = 0L
    private set
  val averageRpuConversionTimeUs: Long
    get() = if (rpuConversionCallCount > 0) totalRpuConversionTimeUs / rpuConversionCallCount else 0L
  val averageSampleProcessingTimeUs: Long
    get() = if (sampleCount > 0) totalSampleProcessingTimeUs / sampleCount else 0L

  // Reusable buffers — grown as needed, never shrunk
  private var outputBuf = ByteArray(INITIAL_BUFFER_SIZE)
  private var outputLen = 0

  // Sample counter for periodic logging
  private var sampleCount = 0L
  private var rpuConversionCallCount = 0L
  private var totalRpuConversionTimeUs = 0L
  private var totalSampleProcessingTimeUs = 0L
  private var loggedSupplementalWrapper = false
  private var outputIsProcessed = false

  internal var baseRecords = DvBaseRecords()
  internal var generateHdr10Plus = false
  internal var initialBufferMs = 0
  internal var contentFrameRate = -1f

  @Volatile internal var sourceProfile: Int? = null
    private set

  private val hdr = HdrTrackAnalysis(::emitClearSample)
  internal val analysisProvider: String get() = hdr.provider
  internal val analysisTiming: HdrAnalysisTiming? get() = hdr.current?.timing
  internal val analysisOverruns: Int get() = hdr.overruns
  internal val generatedHdr10PlusFrames: Long get() = hdr.generated

  @Volatile internal var hasPqFallback = false
    private set
  private var lastAnnexB = false

  internal fun endAnalysis() = hdr.end()

  internal fun resetAnalysis() {
    hdr.seek()
    resetBufferedData()
  }

  private fun emitClearSample(bytes: ByteArray, timestamp: Long, sampleFlags: Int) {
    super.writeTransformedSample(bytes, bytes.size, timestamp, sampleFlags, null)
  }

  override fun writeTransformedSample(
    data: ByteArray,
    length: Int,
    timeUs: Long,
    flags: Int,
    cryptoData: TrackOutput.CryptoData?
  ) {
    val analysis = hdr.current
    val wrapped = (flags and C.BUFFER_FLAG_HAS_SUPPLEMENTAL_DATA) != 0
    val canAnalyze = length <= Hdr10PlusAnalyzer.MAX_BYTES && cryptoData == null
    if (analysis != null && analysis.active && canAnalyze) {
      analysis.offer(data.copyOf(length), timeUs, flags, lengthPrefixed = !lastAnnexB, wrapped = wrapped)
    } else {
      if (analysis?.active == true) endAnalysis()
      super.writeTransformedSample(data, length, timeUs, flags, cryptoData)
    }
  }

  override fun format(format: Format) {
    hdr.clearFormat()
    val startupMs = initialBufferMs
    initialBufferMs = 0
    formatId = format.id
    resetCounters()
    sourceProfile = null
    hasPqFallback = false
    // A new period can change profile, DRM and codec initialization data.
    // Never associate bytes from the previous sample description with it.
    resetBufferedData()
    conversionActive = false
    outputIsProcessed = false
    dvMode = autoRoute?.mode(format) ?: requestedMode
    val transfer = baseRecords.transfer(format)
    retry = autoRoute?.retry(format, dvMode, transfer)
    if (format.drmInitData != null || dvMode == DvConversionMode.DISABLED) {
      delegate.format(format)
      return
    }
    val codecs = format.codecs
    sourceProfile = DvFormatRoute.convertedProfile(codecs, transfer, dvMode)
    if (sourceProfile != null) {
      val codecString = codecs ?: ""
      conversionActive = true
      logInfo("Compatible Dolby Vision stream detected ($codecString), mode=$dvMode")
      when (dvMode) {
        DvConversionMode.DV81 -> logInfo("DV81: Kodi-style libdovi conversion (convert RPU type 62, drop EL type 63)")
        DvConversionMode.HEVC_STRIP -> logInfo("HEVC_STRIP: Kodi-compatible strip (drop RPU type 62 and EL type 63 only)")
        else -> Unit
      }
      logInfo(
        "Original format: mime=${format.sampleMimeType}, codecs=$codecString, " +
          "initData=${format.initializationData.size} entries " +
          "(${format.initializationData.mapIndexed { i, d -> "$i:${d.size}B" }.joinToString()})"
      )
      val strippedInitializationData = stripInitializationData(format.initializationData)

      val compatible = withBaseTransfer(format, transfer)
      hasPqFallback = pqFallback(transfer)
      if (generateHdr10Plus && hasPqFallback) {
        hdr.configure(compatible, strippedInitializationData, startupMs, contentFrameRate)
      }

      val newFormat = rewrittenFormat(compatible, codecString, strippedInitializationData)

      logInfo(
        "Rewritten format: mime=${newFormat.sampleMimeType}, " +
          "codecs=${newFormat.codecs}, initData=${newFormat.initializationData.size} entries"
      )
      delegate.format(newFormat)
      return
    }
    delegate.format(format)
  }

  private fun withBaseTransfer(format: Format, transfer: Int?): Format {
    if (sourceProfile != DvFormatRoute.PROFILE_8 || transfer == null ||
      format.colorInfo?.colorTransfer == transfer
    ) return format
    val color = format.colorInfo?.buildUpon() ?: ColorInfo.Builder()
    return format.buildUpon().setColorInfo(color.setColorTransfer(transfer).build()).build()
  }

  private fun resetCounters() {
    sampleCount = 0L
    convertedRpuCount = 0L
    strippedNalCount = 0L
    strippedElNalCount = 0L
    strippedRpuNalCount = 0L
    strippedInitNalCount = 0L
    rpuConversionFailureCount = 0L
    rpuOutputTooSmallCount = 0L
    rpuConversionCallCount = 0L
    totalRpuConversionTimeUs = 0L
    totalSampleProcessingTimeUs = 0L
  }

  private fun pqFallback(transfer: Int?): Boolean {
    val unspecified = transfer == null || transfer == Format.NO_VALUE
    val pq = transfer == C.COLOR_TRANSFER_ST2084 || (sourceProfile == DvFormatRoute.PROFILE_7 && unspecified)
    return pq && dvMode == DvConversionMode.HEVC_STRIP
  }

  private fun rewrittenFormat(format: Format, codecString: String, strippedInitializationData: List<ByteArray>): Format = when (dvMode) {
    DvConversionMode.DV81 -> {
      // Parse DV level from codec string: "dvhe.07.06" → 6
      val level = codecString.split('.').getOrNull(2)?.toIntOrNull() ?: 6
      val newCodecs = "dvhe.08.%02d".format(java.util.Locale.ROOT, level)
      val dvConfigRecord = buildDv81ConfigRecord(level)
      logInfo("DV81: rewriting to $newCodecs, config=${dvConfigRecord.size}B")

      format.buildUpon()
        .setSampleMimeType(MimeTypes.VIDEO_DOLBY_VISION)
        .setCodecs(newCodecs)
        .setInitializationData(strippedInitializationData + dvConfigRecord)
        .build()
    }
    else -> {
      // HEVC_STRIP: present as plain HEVC
      logInfo("HEVC_STRIP: rewriting to video/hevc")
      format.buildUpon()
        .setSampleMimeType(MimeTypes.VIDEO_H265)
        .setCodecs(null)
        .setInitializationData(strippedInitializationData)
        .build()
    }
  }

  override val transformEnabled: Boolean
    get() = conversionActive

  override val transformedBuffer: ByteArray
    get() = if (outputIsProcessed) outputBuf else inputBuffer

  override fun transformSample(inputLength: Int, flags: Int): Int {
    lastAnnexB = false
    val processStartNs = System.nanoTime()
    if ((flags and C.BUFFER_FLAG_ENCRYPTED) != 0) {
      throw ParserException.createForUnsupportedContainerFeature(
        "Encrypted sample after a Dolby Vision format rewrite"
      )
    }

    return try {
      if (!processSampleData(flags, inputLength)) {
        outputIsProcessed = true
        -1
      } else {
        outputIsProcessed = true
        recordSampleProcessing((System.nanoTime() - processStartNs) / 1_000L)
        if (outputLen == 0) -1 else outputLen
      }
    } catch (e: Exception) {
      outputIsProcessed = false
      logError("Dolby Vision sample rewrite failed", e)
      throw ParserException.createForMalformedContainer("Invalid Dolby Vision access unit", e)
    }
  }

  /**
   * Process a sample, unwrapping Media3 supplemental-data framing when present.
   *
   * Samples with C.BUFFER_FLAG_HAS_SUPPLEMENTAL_DATA are stored as:
   * [4-byte big-endian main sample size][main sample][supplemental data].
   * Only the main sample contains video NALs and should be rewritten.
   */
  private fun processSampleData(flags: Int, dataLen: Int): Boolean {
    if ((flags and C.BUFFER_FLAG_HAS_SUPPLEMENTAL_DATA) == 0) {
      processNalUnits(0, dataLen)
      return true
    }

    if (dataLen < 4) {
      logWarn("Bad supplemental sample: ${dataLen}B is too small; dropping sample")
      return false
    }

    val mainSampleLen = readInt32BE(inputBuffer, 0)
    if (mainSampleLen < 0 || mainSampleLen > dataLen - 4) {
      logWarn("Bad supplemental sample: mainLen=$mainSampleLen total=$dataLen; dropping sample")
      return false
    }

    val supplementalLen = dataLen - 4 - mainSampleLen
    if (!loggedSupplementalWrapper) {
      loggedSupplementalWrapper = true
      logDebug(
        "Supplemental wrapper detected: total=${dataLen}B, main=${mainSampleLen}B, " +
          "supplemental=${supplementalLen}B, innerFirstBytes=${formatBytes(inputBuffer, 4, 8)}"
      )
    }

    processNalUnits(4, mainSampleLen)

    val processedMainLen = outputLen
    if (processedMainLen == 0) return true

    ensureOutputCapacity(4 + processedMainLen + supplementalLen)
    System.arraycopy(outputBuf, 0, outputBuf, 4, processedMainLen)
    writeInt32BE(outputBuf, 0, processedMainLen)
    if (supplementalLen > 0) {
      System.arraycopy(inputBuffer, 4 + mainSampleLen, outputBuf, 4 + processedMainLen, supplementalLen)
    }
    outputLen = 4 + processedMainLen + supplementalLen

    if (sampleCount <= 3 || (sampleCount % 500 == 0L)) {
      logDebug(
        "Sample #$sampleCount (Supplemental): main=${mainSampleLen}B -> ${processedMainLen}B, " +
          "supplemental=${supplementalLen}B, total=${dataLen}B -> ${outputLen}B"
      )
    }
    return true
  }

  /**
   * Process NAL units in sampleBuf[dataOffset..dataOffset+dataLen). Auto-detects format:
   * - Annex B (00 00 00 01 / 00 00 01 start codes) — used by MatroskaExtractor
   * - Length-prefixed (4-byte big-endian length) — used by Mp4Extractor
   *
   * Result is written to outputBuf[0..outputLen).
   */
  private fun processNalUnits(dataOffset: Int, dataLen: Int) {
    outputLen = 0
    if (dataLen < 4) {
      ensureOutputCapacity(dataLen)
      System.arraycopy(inputBuffer, dataOffset, outputBuf, 0, dataLen)
      outputLen = dataLen
      return
    }

    // A 256..511 byte length shares its first three bytes with Annex B.
    // Trust lengths only if every HEVC header is valid and the chain covers
    // exactly the main sample, excluding any Media3 supplemental payload.
    val isAnnexB = !validLengthChain(dataOffset, dataLen) &&
      inputBuffer[dataOffset].toInt() == 0 &&
      inputBuffer[dataOffset + 1].toInt() == 0 &&
      (
        inputBuffer[dataOffset + 2].toInt() == 1 ||
          (inputBuffer[dataOffset + 2].toInt() == 0 && inputBuffer[dataOffset + 3].toInt() == 1)
        )

    if (sampleCount == 0L) {
      logDebug(
        "NAL format detected: ${if (isAnnexB) "Annex B" else "length-prefixed"}, " +
          "first bytes: ${formatBytes(inputBuffer, dataOffset, 8)}"
      )
    }

    lastAnnexB = isAnnexB
    if (isAnnexB) processAnnexBNals(dataOffset, dataLen) else processLengthPrefixedNals(dataOffset, dataLen)
  }

  private fun validLengthChain(offset: Int, length: Int): Boolean {
    val end = offset + length
    var pos = offset
    while (end - pos >= 6) {
      val size = readInt32BE(inputBuffer, pos)
      val validSize = size in 2..(end - pos - 4)
      if (!validSize ||
        inputBuffer[pos + 4].toInt() < 0 ||
        (inputBuffer[pos + 5].toInt() and TEMPORAL_ID_MASK) == 0
      ) {
        return false
      }
      pos += size + 4
    }
    return pos == end
  }

  /** Process Annex B formatted NAL units (MKV path). Scans inline, no list allocation. */
  private fun processAnnexBNals(dataOffset: Int, dataLen: Int) {
    ensureOutputCapacity(dataLen)
    val dataEnd = dataOffset + dataLen
    var kept = 0
    var stripped = 0

    // Find first start code
    var scEnd = -1
    var i = dataOffset
    while (i < dataEnd - 2) {
      if (inputBuffer[i] == 0.toByte() && inputBuffer[i + 1] == 0.toByte()) {
        if (i + 3 < dataEnd && inputBuffer[i + 2] == 0.toByte() && inputBuffer[i + 3] == 1.toByte()) {
          scEnd = i + 4
          break
        } else if (inputBuffer[i + 2] == 1.toByte()) {
          scEnd = i + 3
          break
        }
      }
      i++
    }

    if (scEnd < 0) {
      // No start codes found — pass through
      System.arraycopy(inputBuffer, dataOffset, outputBuf, 0, dataLen)
      outputLen = dataLen
      sampleCount++
      return
    }

    var nalStart = scEnd

    while (nalStart < dataEnd) {
      // Find next start code to determine end of current NAL
      var nalEnd = dataEnd
      i = nalStart
      while (i < dataEnd - 2) {
        if (inputBuffer[i] == 0.toByte() && inputBuffer[i + 1] == 0.toByte()) {
          if (i + 3 < dataEnd && inputBuffer[i + 2] == 0.toByte() && inputBuffer[i + 3] == 1.toByte()) {
            nalEnd = i
            break
          } else if (inputBuffer[i + 2] == 1.toByte()) {
            nalEnd = i
            break
          }
        }
        i++
      }

      val nalLen = nalEnd - nalStart
      if (nalLen > 0) {
        val action = processNalInline(nalStart, nalLen)
        if (action == NalAction.KEEP) {
          ensureOutputCapacity(outputLen + 4 + nalLen)
          System.arraycopy(ANNEX_B_START_CODE, 0, outputBuf, outputLen, 4)
          outputLen += 4
          System.arraycopy(inputBuffer, nalStart, outputBuf, outputLen, nalLen)
          outputLen += nalLen
          kept++
        } else if (action == NalAction.CONVERT) {
          val convertedLen = convertRpuIntoOutput(nalStart, nalLen, outputLen + 4)
          if (convertedLen >= 0) {
            System.arraycopy(ANNEX_B_START_CODE, 0, outputBuf, outputLen, 4)
            outputLen += 4
            outputLen += convertedLen
            convertedRpuCount++
            kept++
          } else {
            recordStrippedNal(action)
            stripped++
          }
        } else {
          recordStrippedNal(action)
          stripped++
        }
      }

      // Advance past the next start code
      if (nalEnd >= dataEnd) break
      nalStart = if (nalEnd + 3 < dataEnd && inputBuffer[nalEnd + 2] == 0.toByte() && inputBuffer[nalEnd + 3] == 1.toByte()) {
        nalEnd + 4
      } else {
        nalEnd + 3
      }
    }

    sampleCount++
    if (sampleCount <= 3 || (sampleCount % 500 == 0L)) {
      logDebug(
        "Sample #$sampleCount (AnnexB): ${dataLen}B -> ${outputLen}B, " +
          "kept=$kept stripped=$stripped NALs"
      )
    }
  }

  /** Process length-prefixed NAL units (MP4 path). */
  private fun processLengthPrefixedNals(dataOffset: Int, dataLen: Int) {
    ensureOutputCapacity(dataLen)
    val dataEnd = dataOffset + dataLen
    var pos = dataOffset
    var kept = 0
    var stripped = 0

    while (pos + 4 <= dataEnd) {
      val nalLen = ((inputBuffer[pos].toInt() and 0xFF) shl 24) or
        ((inputBuffer[pos + 1].toInt() and 0xFF) shl 16) or
        ((inputBuffer[pos + 2].toInt() and 0xFF) shl 8) or
        (inputBuffer[pos + 3].toInt() and 0xFF)

      require(nalLen >= 2 && nalLen <= dataEnd - pos - 4) { "Invalid HEVC NAL length $nalLen" }

      val nalStart = pos + 4
      val action = processNalInline(nalStart, nalLen)
      if (action == NalAction.KEEP) {
        ensureOutputCapacity(outputLen + 4 + nalLen)
        writeInt32BE(outputBuf, outputLen, nalLen)
        outputLen += 4
        System.arraycopy(inputBuffer, nalStart, outputBuf, outputLen, nalLen)
        outputLen += nalLen
        kept++
      } else if (action == NalAction.CONVERT) {
        val convertedLen = convertRpuIntoOutput(nalStart, nalLen, outputLen + 4)
        if (convertedLen >= 0) {
          writeInt32BE(outputBuf, outputLen, convertedLen)
          outputLen += 4
          outputLen += convertedLen
          convertedRpuCount++
          kept++
        } else {
          recordStrippedNal(action)
          stripped++
        }
      } else {
        recordStrippedNal(action)
        stripped++
      }

      pos += 4 + nalLen
    }
    require(pos == dataEnd) { "Truncated HEVC length field" }

    sampleCount++
    if (sampleCount <= 3 || (sampleCount % 500 == 0L)) {
      logDebug(
        "Sample #$sampleCount (LenPrefix): ${dataLen}B -> ${outputLen}B, " +
          "kept=$kept stripped=$stripped NALs"
      )
    }
  }

  private fun recordStrippedNal(action: NalAction) {
    strippedNalCount++
    // CONVERT reaches here only after conversion fails; raw P7 RPUs are not safe in P8.1 output.
    when (action) {
      NalAction.STRIP_RPU, NalAction.CONVERT -> strippedRpuNalCount++
      NalAction.STRIP_EL -> strippedElNalCount++
      NalAction.KEEP -> Unit
    }
  }

  private fun convertRpuIntoOutput(nalStart: Int, nalLen: Int, outputOffset: Int): Int {
    ensureOutputCapacity(outputOffset + MAX_CONVERTED_RPU_SIZE)

    var retriedAfterResize = false
    while (true) {
      val startNs = System.nanoTime()
      val written = DoviBridge.convertRpuNalu(
        payload = inputBuffer,
        payloadOffset = nalStart,
        payloadLength = nalLen,
        output = outputBuf,
        outputOffset = outputOffset,
        outputCapacity = outputBuf.size,
        mode = LIBDOVI_MODE_TO_81
      )
      totalRpuConversionTimeUs += (System.nanoTime() - startNs) / 1_000L
      rpuConversionCallCount++

      if (written >= 0) return written

      if (written == DoviBridge.DESTINATION_TOO_SMALL) {
        rpuOutputTooSmallCount++
        if (!retriedAfterResize) {
          val doubled = if (outputBuf.size <= Int.MAX_VALUE / 2) outputBuf.size * 2 else Int.MAX_VALUE
          ensureOutputCapacity(maxOf(doubled, outputOffset + MAX_CONVERTED_RPU_SIZE))
          retriedAfterResize = true
          continue
        }
      }

      rpuConversionFailureCount++
      return written
    }
  }

  private fun recordSampleProcessing(elapsedUs: Long) {
    totalSampleProcessingTimeUs += elapsedUs
    if (sampleCount <= 3 || (sampleCount > 0 && sampleCount % 500 == 0L)) {
      logDebug(
        "Perf: avgSample=${averageSampleProcessingTimeUs}us, " +
          "avgRpu=${averageRpuConversionTimeUs}us, converted=$convertedRpuCount, " +
          "rpuFailures=$rpuConversionFailureCount, rpuTooSmall=$rpuOutputTooSmallCount"
      )
    }
  }

  private fun stripInitializationData(initializationData: List<ByteArray>): List<ByteArray> {
    if (initializationData.isEmpty()) return emptyList()

    val stripped = ArrayList<ByteArray>(initializationData.size)
    var beforeBytes = 0
    var afterBytes = 0
    var droppedBuffers = 0

    for (data in initializationData) {
      beforeBytes += data.size
      val processed = stripInitializationAnnexB(data)
      if (processed == null) {
        // Media3's HEVC init data is normally Annex B. Non-AnnexB entries in
        // Dolby Vision formats are typically dvcC/dvvC records, which must not
        // be forwarded when advertising plain HEVC.
        droppedBuffers++
        continue
      }
      if (processed.isEmpty()) {
        droppedBuffers++
        continue
      }
      afterBytes += processed.size
      stripped.add(processed)
    }

    logInfo(
      "Init data stripped: ${initializationData.size} entries/${beforeBytes}B -> " +
        "${stripped.size} entries/${afterBytes}B, strippedNals=$strippedInitNalCount, " +
        "droppedBuffers=$droppedBuffers"
    )

    return stripped
  }

  private fun stripInitializationAnnexB(data: ByteArray): ByteArray? {
    if (data.isEmpty()) return data

    val firstStartCodeEnd = findStartCodeEnd(data, 0) ?: return null
    ensureOutputCapacity(data.size)
    outputLen = 0

    var kept = 0
    var stripped = 0
    var nalStart = firstStartCodeEnd

    while (nalStart < data.size) {
      val nalEnd = findNextStartCodeOffset(data, nalStart) ?: data.size
      val nalLen = nalEnd - nalStart
      if (nalLen > 0) {
        when (classifyNal(data, nalStart, nalLen, convertRpu = false)) {
          NalAction.KEEP -> {
            ensureOutputCapacity(outputLen + 4 + nalLen)
            System.arraycopy(ANNEX_B_START_CODE, 0, outputBuf, outputLen, 4)
            outputLen += 4
            System.arraycopy(data, nalStart, outputBuf, outputLen, nalLen)
            outputLen += nalLen
            kept++
          }
          else -> {
            strippedInitNalCount++
            stripped++
          }
        }
      }

      if (nalEnd >= data.size) break
      nalStart = findStartCodeEnd(data, nalEnd) ?: break
    }

    logDebug("Init data sample: ${data.size}B -> ${outputLen}B, kept=$kept stripped=$stripped NALs")
    return outputBuf.copyOf(outputLen)
  }

  /** Classify a NAL at sampleBuf[offset..offset+len) without copying. */
  private fun processNalInline(offset: Int, len: Int): NalAction = classifyNal(inputBuffer, offset, len, convertRpu = dvMode == DvConversionMode.DV81)

  private fun ensureOutputCapacity(needed: Int) {
    if (outputBuf.size < needed) {
      outputBuf = outputBuf.copyOf(maxOf(needed, outputBuf.size * 2))
    }
  }

  private fun logDebug(message: String) {
    Log.d(TAG, message)
    emitLog?.invoke("debug", "dv-convert", message)
  }

  private fun logInfo(message: String) {
    Log.i(TAG, message)
    emitLog?.invoke("info", "dv-convert", message)
  }

  private fun logWarn(message: String) {
    Log.w(TAG, message)
    emitLog?.invoke("warn", "dv-convert", message)
  }

  private fun logError(message: String, throwable: Throwable) {
    Log.e(TAG, message, throwable)
    emitLog?.invoke("error", "dv-convert", "$message: ${throwable.message}")
  }
}

private const val DOVI_RPU_NAL_TYPE = 62
private const val DOVI_EL_NAL_TYPE = 63
private const val HEVC_NAL_TYPE_MASK = 0x3F
private const val HEVC_NAL_HEADER_SIZE = 2
private const val ANNEX_B_SHORT_START_CODE_SIZE = 3
private const val ANNEX_B_LONG_START_CODE_SIZE = 4
private const val ANNEX_B_TERMINATOR_BYTE = 1
private const val BYTE_MASK = 0xFF
private const val INT32_LAST_BYTE_OFFSET = 3
private const val BYTE_SHIFT_8 = 8
private const val BYTE_SHIFT_16 = 16
private const val BYTE_SHIFT_24 = 24

private enum class NalAction { KEEP, STRIP_RPU, STRIP_EL, CONVERT }

private fun findStartCodeEnd(data: ByteArray, from: Int): Int? {
  val start = findNextStartCodeOffset(data, from) ?: return null
  return start + if (data[start + 2] == 0.toByte()) ANNEX_B_LONG_START_CODE_SIZE else ANNEX_B_SHORT_START_CODE_SIZE
}

private fun findNextStartCodeOffset(data: ByteArray, from: Int): Int? {
  var i = from
  var result: Int? = null
  while (result == null && i <= data.size - ANNEX_B_SHORT_START_CODE_SIZE) {
    if (data[i] == 0.toByte() && data[i + 1] == 0.toByte()) {
      if (
        i + ANNEX_B_LONG_START_CODE_SIZE <= data.size &&
        data[i + 2] == 0.toByte() &&
        data[i + INT32_LAST_BYTE_OFFSET] == ANNEX_B_TERMINATOR_BYTE.toByte()
      ) {
        result = i
      } else if (data[i + 2] == 1.toByte()) {
        result = i
      }
    }
    i++
  }
  return result
}

private fun classifyNal(data: ByteArray, offset: Int, len: Int, convertRpu: Boolean): NalAction {
  if (len < HEVC_NAL_HEADER_SIZE) return NalAction.KEEP
  val nalType = (data[offset].toInt() ushr 1) and HEVC_NAL_TYPE_MASK
  return when {
    nalType == DOVI_RPU_NAL_TYPE && convertRpu -> NalAction.CONVERT
    nalType == DOVI_RPU_NAL_TYPE -> NalAction.STRIP_RPU
    nalType == DOVI_EL_NAL_TYPE -> NalAction.STRIP_EL
    else -> NalAction.KEEP
  }
}

private fun writeInt32BE(buf: ByteArray, offset: Int, value: Int) {
  buf[offset] = ((value ushr BYTE_SHIFT_24) and BYTE_MASK).toByte()
  buf[offset + 1] = ((value ushr BYTE_SHIFT_16) and BYTE_MASK).toByte()
  buf[offset + 2] = ((value ushr BYTE_SHIFT_8) and BYTE_MASK).toByte()
  buf[offset + INT32_LAST_BYTE_OFFSET] = (value and BYTE_MASK).toByte()
}

private fun readInt32BE(buf: ByteArray, offset: Int): Int = ((buf[offset].toInt() and BYTE_MASK) shl BYTE_SHIFT_24) or
  ((buf[offset + 1].toInt() and BYTE_MASK) shl BYTE_SHIFT_16) or
  ((buf[offset + 2].toInt() and BYTE_MASK) shl BYTE_SHIFT_8) or
  (buf[offset + INT32_LAST_BYTE_OFFSET].toInt() and BYTE_MASK)

@Suppress("MagicNumber") // Byte offsets and flags follow the Dolby Vision configuration-record layout.
private fun buildDv81ConfigRecord(level: Int): ByteArray {
  val record = ByteArray(24)
  record[0] = 0x01
  record[1] = 0x00
  record[2] = ((8 shl 1) or ((level ushr 5) and 0x01)).toByte()
  record[3] = (((level and 0x1F) shl 3) or 0x05).toByte()
  record[4] = (1 shl 4).toByte()
  return record
}

@Suppress("MagicNumber") // The printf width is part of the byte-format string.
private fun formatBytes(data: ByteArray, offset: Int, length: Int): String {
  val end = minOf(data.size, offset + length)
  if (offset >= end) return ""
  return (offset until end).joinToString(" ") { "%02X".format(data[it]) }
}

/** Own one analyzer per sample description, retaining its counters at EOF. */
@OptIn(UnstableApi::class)
private class HdrTrackAnalysis(private val emit: (ByteArray, Long, Int) -> Unit) {
  private companion object {
    const val MAX_INIT_BYTES = 1024L * 1024
  }

  @Volatile var current: Hdr10PlusAnalyzer? = null
    private set

  @Volatile private var lastProvider = "none"

  @Volatile private var finishedOverruns = 0

  @Volatile private var finishedSamples = 0L
  private var factory: (() -> Hdr10PlusAnalyzer)? = null
  val provider: String get() = current?.provider ?: lastProvider
  val overruns: Int get() = current?.overruns ?: finishedOverruns
  val generated: Long get() = current?.generated ?: finishedSamples

  fun configure(format: Format, init: List<ByteArray>, startupMs: Int, reportedFps: Float) {
    val length = init.sumOf { it.size.toLong() }
    if (length !in 1L..MAX_INIT_BYTES) return
    val bytes = java.io.ByteArrayOutputStream(length.toInt())
    init.forEach { bytes.write(it) }
    val csd = bytes.toByteArray()
    val rate = HdrAnalysisTiming.sourceRate(format.frameRate, reportedFps)
    // Pass the hint only to the auxiliary codec. Presentation keeps the
    // extractor's original frame rate, including an unspecified rate.
    val auxiliary = if (rate > 0) format.buildUpon().setFrameRate(rate).build() else format
    val accelerate = { P010Decoder.open(auxiliary, csd) }
    factory = {
      Hdr10PlusAnalyzer(csd, format.frameRate, accelerate, emit).also {
        it.timing.updateRate(reportedFps)
      }
    }
    current = factory?.invoke()?.also { it.timing.prebuffer(startupMs) }
  }

  fun end() {
    val active = current ?: return
    active.end()
    lastProvider = active.provider
    finishedSamples = active.generated
    finishedOverruns = active.overruns
    current = null
  }

  fun clearFormat() {
    end()
    factory = null
    lastProvider = "none"
    finishedSamples = 0L
    finishedOverruns = 0
  }

  fun seek() {
    current?.discard()
    // Seeking after EOF can reuse this extractor without a new format.
    if (current == null) current = factory?.invoke()
  }
}
