package com.edde746.plezy.exoplayer

import androidx.media3.common.C
import androidx.media3.common.ColorInfo
import androidx.media3.common.DataReader
import androidx.media3.common.Format
import androidx.media3.common.MimeTypes
import androidx.media3.common.PlaybackException
import androidx.media3.common.util.ParsableByteArray
import androidx.media3.extractor.DefaultExtractorInput
import androidx.media3.extractor.Extractor
import androidx.media3.extractor.ExtractorInput
import androidx.media3.extractor.ExtractorOutput
import androidx.media3.extractor.PositionHolder
import androidx.media3.extractor.SeekMap
import androidx.media3.extractor.TrackOutput
import androidx.media3.extractor.mp4.FragmentedMp4Extractor
import androidx.media3.extractor.mp4.Mp4Extractor
import androidx.media3.extractor.text.DefaultSubtitleParserFactory
import com.edde746.plezy.libass.media.AssHandler
import java.io.ByteArrayOutputStream
import java.io.File
import java.nio.ByteBuffer
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class DoviConvertingTrackOutputTest {

  @Test
  fun malformedSupplementalSampleIsDroppedAndNextSampleRecovers() {
    val delegate = RecordingTrackOutput()
    val messages = mutableListOf<String>()
    val output = DoviConvertingTrackOutput(delegate, emitLog = { _, _, message -> messages.add(message) })
    activateProfile7(output)

    feed(output, ByteArray(3), C.BUFFER_FLAG_HAS_SUPPLEMENTAL_DATA)

    val malformed = ByteArray(5_882)
    writeInt32Be(malformed, 0, 279_101)
    feed(output, malformed, C.BUFFER_FLAG_HAS_SUPPLEMENTAL_DATA)

    assertEquals(0, delegate.samples.size)
    assertTrue(messages.any { it.contains("mainLen=279101 total=5882; dropping sample") })
    assertTrue(messages.any { it.contains("3B is too small; dropping sample") })

    val valid = supplementalSample(
      main = byteArrayOf(0, 0, 0, 1, 0x40, 0x01),
      supplemental = byteArrayOf(0x55)
    )
    feed(output, valid, C.BUFFER_FLAG_HAS_SUPPLEMENTAL_DATA)

    assertEquals(1, delegate.samples.size)
    assertArrayEquals(valid, delegate.samples.single())
  }

  @Test
  fun repeatedExtractorSeeksDoNotLeakInterruptedSamplesIntoPlayback() {
    val extractor = RecordingExtractor()
    val delegateTrack = RecordingTrackOutput()
    val output = RecordingExtractorOutput(delegateTrack)
    val messages = mutableListOf<String>()
    val wrapper = DoviExtractorWrapper(extractor, emitLog = { _, _, message -> messages.add(message) })
    wrapper.init(output)
    val wrappedTrack = extractor.output.track(1, C.TRACK_TYPE_VIDEO)
    activateProfile7(wrappedTrack)

    repeat(2) { index ->
      val interrupted = ByteArray(5_882)
      writeInt32Be(interrupted, 0, 279_101)
      wrappedTrack.sampleData(
        ParsableByteArray(interrupted),
        interrupted.size,
        TrackOutput.SAMPLE_DATA_PART_MAIN
      )
      wrapper.seek(1234L + index, 5_000L + index)
    }

    val valid = supplementalSample(
      main = byteArrayOf(0, 0, 0, 1, 0x40, 0x01),
      supplemental = byteArrayOf(0x55)
    )
    feed(wrappedTrack, valid, C.BUFFER_FLAG_HAS_SUPPLEMENTAL_DATA)

    assertEquals(2, extractor.seekCount)
    assertEquals(1235L, extractor.seekPosition)
    assertEquals(5_001L, extractor.seekTimeUs)
    assertEquals(1, delegateTrack.samples.size)
    assertArrayEquals(valid, delegateTrack.samples.single())
    assertTrue(messages.none { it.startsWith("Bad supplemental sample") })
  }

  @Test fun diagnosticsBelongToTheSniffedExtractorAndSelectedVideoId() {
    val extractor = RecordingExtractor()
    val wrapper = DoviExtractorWrapper(extractor)
    var active: DoviExtractorWrapper? = null
    wrapper.onSelected = { active = it }
    assertEquals(null, active)
    wrapper.init(RecordingExtractorOutput(RecordingTrackOutput()))
    assertEquals(wrapper, active)
    val track = Format.Builder().setCodecs("dvhe.07.06").setSampleMimeType(MimeTypes.VIDEO_DOLBY_VISION)
    extractor.output.track(1, C.TRACK_TYPE_VIDEO).format(track.setId("a").build())
    assertEquals(true, wrapper.hasPqFallback())
    extractor.output.track(2, C.TRACK_TYPE_VIDEO).format(track.setId("b").setCodecs("dvhe.05.06").build())
    assertEquals(false, wrapper.hasPqFallback())
    assertEquals(null, wrapper.selectedTrack(null))
    assertEquals(7, wrapper.selectedTrack("a")?.sourceProfile)
    assertEquals(false, wrapper.selectedTrack("b")?.conversionActive)
    wrapper.release()
    assertEquals(null, wrapper.selectedTrack("a"))
  }

  @Test fun choosesProfilesAndLevelsIndependentlyForEveryFormat() {
    val low = Format.Builder().setSampleMimeType(MimeTypes.VIDEO_DOLBY_VISION)
      .setCodecs("dvhe.07.06").setWidth(3840).setHeight(2160).setFrameRate(24f).build()
    val high = low.buildUpon().setCodecs("dvhe.07.09").setFrameRate(60f).build()
    val single = high.buildUpon().setCodecs("dvh1.08.09").build()
    val route = DvFormatRoute(true, true, emptyMap()) { profile, level, format ->
      profile == 8 || (level <= 6 && format.frameRate <= 24f)
    }
    assertEquals(DvConversionMode.DISABLED, route.mode(low))
    assertEquals(DvConversionMode.DV81, route.mode(high))
    assertEquals(DvConversionMode.DISABLED, route.mode(single))
    val retry = DvFormatRoute(true, true, mapOf(7 to DvConversionMode.DV81)) { _, _, _ -> true }
    assertEquals(DvConversionMode.DV81, retry.mode(low))
    assertEquals(DvConversionMode.DISABLED, retry.mode(single))
    val missingBridge = DvFormatRoute(true, false, emptyMap()) { profile, _, _ -> profile == 8 }
    assertEquals(DvConversionMode.HEVC_STRIP, missingBridge.mode(low))
    assertEquals(DvConversionMode.DISABLED, missingBridge.mode(single))
    val noDisplay = DvFormatRoute(false, true, emptyMap()) { _, _, _ -> true }
    assertEquals(DvConversionMode.HEVC_STRIP, noDisplay.mode(single))
    assertEquals(DvConversionMode.DISABLED, noDisplay.mode(low.buildUpon().setCodecs("dvhe.05.06").build()))
  }

  @Test fun onlyVideoDecoderFailuresSpendDolbyRetries() {
    val audio = Format.Builder().setSampleMimeType(MimeTypes.AUDIO_AAC).build()
    val video = Format.Builder().setSampleMimeType(MimeTypes.VIDEO_DOLBY_VISION).build()
    val error = PlaybackException.ERROR_CODE_DECODING_FAILED
    assertEquals(false, DvRetry.acceptsError(error, audio))
    assertEquals(false, DvRetry.acceptsError(error, null))
    assertEquals(false, DvRetry.acceptsError(PlaybackException.ERROR_CODE_IO_BAD_HTTP_STATUS, video))
    assertEquals(true, DvRetry.acceptsError(error, video))
  }

  @Test fun nativeAndConvertedRejectionsReachTheRightBaseOnce() {
    val record = RecordingTrackOutput()
    val track = DoviConvertingTrackOutput(record)
    val retries = mutableMapOf<Int, DvConversionMode>()
    track.autoRoute = DvFormatRoute(true, true, retries) { _, _, _ -> true }
    activateProfile7(track)
    assertEquals(DvRetry(7, DvConversionMode.DV81), track.retry)
    retries[7] = DvConversionMode.DV81
    activateProfile7(track)
    assertEquals("dvhe.08.06", record.formats.last().codecs)
    assertEquals(DvRetry(7, DvConversionMode.HEVC_STRIP), track.retry)
    retries[7] = DvConversionMode.HEVC_STRIP
    activateProfile7(track)
    assertEquals(MimeTypes.VIDEO_H265, record.formats.last().sampleMimeType)
    assertEquals(null, track.retry)
    val single = Format.Builder().setSampleMimeType(MimeTypes.VIDEO_DOLBY_VISION).setCodecs("dvhe.08.06")
    track.format(single.build())
    assertEquals(null, track.retry)
    val hlg = single.setColorInfo(ColorInfo.Builder().setColorTransfer(C.COLOR_TRANSFER_HLG).build()).build()
    track.format(hlg)
    assertEquals(DvConversionMode.DISABLED, track.dvMode)
    assertEquals(DvRetry(8, DvConversionMode.HEVC_STRIP), track.retry)
    retries[8] = DvConversionMode.HEVC_STRIP
    track.format(hlg)
    assertEquals(MimeTypes.VIDEO_H265, record.formats.last().sampleMimeType)
    assertEquals(C.COLOR_TRANSFER_HLG, record.formats.last().colorInfo?.colorTransfer)
    assertEquals(null, track.retry)
  }

  @Test fun compatibleProfile8RetainsItsTransferAndSourceIdentity() {
    val track = RecordingTrackOutput()
    val output = DoviConvertingTrackOutput(track)
    activateProfile7(output)
    assertEquals(7, output.sourceProfile)
    val single = Format.Builder().setSampleMimeType(MimeTypes.VIDEO_DOLBY_VISION).setCodecs("dvh1.08.06")
    for (transfer in listOf(C.COLOR_TRANSFER_ST2084, C.COLOR_TRANSFER_HLG, C.COLOR_TRANSFER_SDR)) {
      output.format(single.setColorInfo(ColorInfo.Builder().setColorTransfer(transfer).build()).build())
      assertEquals(transfer == C.COLOR_TRANSFER_ST2084, output.hasPqFallback)
      assertEquals(8, output.sourceProfile)
      assertEquals(MimeTypes.VIDEO_H265, track.formats.last().sampleMimeType)
      assertEquals(transfer, track.formats.last().colorInfo?.colorTransfer)
      val slice = byteArrayOf(0, 0, 0, 1, 2, 1, 4)
      feed(output, slice + byteArrayOf(0, 0, 0, 1, 124, 1, 4), 0)
      assertArrayEquals(slice, track.samples.last())
    }
    output.format(single.setColorInfo(null).build())
    assertEquals(false, output.hasPqFallback)
    assertEquals(null, output.sourceProfile)
    assertEquals(MimeTypes.VIDEO_DOLBY_VISION, track.formats.last().sampleMimeType)
  }

  @Test fun formatSwitchRewritesEachDescriptionAndStopsAtSingleLayer() {
    val track = RecordingTrackOutput()
    val output = DoviConvertingTrackOutput(track)
    repeat(2) { activateProfile7(output) }
    assertEquals(listOf(MimeTypes.VIDEO_H265, MimeTypes.VIDEO_H265), track.formats.map { it.sampleMimeType })
    val single = Format.Builder().setSampleMimeType(MimeTypes.VIDEO_DOLBY_VISION).setCodecs("dvh1.08.06").build()
    output.format(single)
    assertEquals(single, track.formats.last())
    val rpu = byteArrayOf(0, 0, 0, 1, 124, 1, 4)
    feed(output, rpu, 0)
    assertArrayEquals(rpu, track.samples.single())
  }

  @Test fun lengthPrefixCollisionAndEncryptedSamples() {
    val track = RecordingTrackOutput()
    val output = DoviConvertingTrackOutput(track)
    activateProfile7(output)
    for (size in listOf(255, 256, 300, 511, 512)) {
      val sample = ByteArray(size + 4) { 0x45 }
      writeInt32Be(sample, 0, size)
      sample[4] = 126
      sample[5] = 1
      feed(output, sample, 0)
    }
    assertTrue(track.samples.isEmpty())
    org.junit.Assert.assertThrows(androidx.media3.common.ParserException::class.java) {
      feed(output, byteArrayOf(0, 0, 0, 1, 126, 1), C.BUFFER_FLAG_ENCRYPTED)
    }
    assertTrue(track.samples.isEmpty())
  }

  private fun record(id: Int): ByteArray = ByteArray(24).apply {
    this[0] = 1
    this[2] = 16
    this[3] = 0x35
    this[4] = (id shl 4).toByte()
  }

  private fun profile8(id: Int) = Format.Builder().setId(id).setCodecs("dvhe.08.06")
    .setSampleMimeType(MimeTypes.VIDEO_DOLBY_VISION)

  @Test fun usesMatroskaBaseRecordForNativeRetryAndRetainsOriginalColourFields() {
    val target = RecordingTrackOutput()
    val output = DoviConvertingTrackOutput(target)
    val retries = mutableMapOf<Int, DvConversionMode>()
    output.autoRoute = DvFormatRoute(true, true, retries) { _, _, _ -> true }
    val records = output.baseRecords
    val color = ColorInfo.Builder().setColorRange(C.COLOR_RANGE_LIMITED).build()
    for ((id, transfer) in listOf(1 to C.COLOR_TRANSFER_ST2084, 2 to C.COLOR_TRANSFER_SDR, 4 to C.COLOR_TRANSFER_HLG)) {
      retries.clear()
      records.matroska(id, record(id))
      val original = profile8(id).setColorInfo(color).build()
      output.format(original)
      assertEquals(original, target.formats.last())
      assertEquals(DvRetry(8, DvConversionMode.HEVC_STRIP), output.retry)
      retries[8] = DvConversionMode.HEVC_STRIP
      output.format(original)
      val compatible = target.formats.last()
      assertEquals(MimeTypes.VIDEO_H265, compatible.sampleMimeType)
      assertEquals(transfer, compatible.colorInfo?.colorTransfer)
      assertEquals(C.COLOR_RANGE_LIMITED, compatible.colorInfo?.colorRange)
      assertEquals(id == 1, output.hasPqFallback)
    }
    records.matroska(4, null)
    output.format(profile8(4).build())
    assertEquals(MimeTypes.VIDEO_DOLBY_VISION, target.formats.last().sampleMimeType)
  }

  @Test fun profileSevenRequiresCompatibleRecordsAndPqBeforeConversionOrRetry() {
    val track = RecordingTrackOutput()
    val output = DoviConvertingTrackOutput(track)
    val config = record(6).apply {
      this[2] = 14
      this[3] = 0x37
    }
    val seven = profile8(9).setCodecs("dvhe.07.06")
    val color = ColorInfo.Builder().setColorTransfer(C.COLOR_TRANSFER_HLG).build()
    for (bad in listOf(
      record(1),
      config.copyOf(4),
      config.clone().apply { this[3] = 0x35 },
      config.clone().apply { this[4] = 0x10 }
    )) {
      output.baseRecords.matroska(9, bad)
      val original = seven.build()
      output.format(original)
      assertEquals(original, track.formats.last())
      assertEquals(false, output.hasPqFallback)
    }
    output.baseRecords.matroska(9, config)
    output.format(seven.build())
    val fallback = track.formats.last().colorInfo
    assertEquals(C.COLOR_TRANSFER_ST2084, fallback?.colorTransfer)
    assertEquals(C.COLOR_SPACE_BT2020, fallback?.colorSpace)
    assertEquals(C.COLOR_RANGE_LIMITED, fallback?.colorRange)
    val conflict = seven.setColorInfo(color).build()
    output.autoRoute = DvFormatRoute(true, true, emptyMap()) { _, _, _ -> true }
    output.format(conflict)
    assertEquals(null, output.retry)
    output.autoRoute = DvFormatRoute(true, true, emptyMap()) { p, _, _ -> p == 8 }
    output.format(conflict)
    assertEquals(conflict, track.formats.last())
    assertEquals(false, output.conversionActive)
    assertEquals(null, output.retry)
  }

  @Test fun incompatibleColourNeverEnablesGenerationOrStripping() {
    val target = RecordingTrackOutput()
    val output = DoviConvertingTrackOutput(target)
    for (color in listOf(
      ColorInfo.Builder().setColorSpace(C.COLOR_SPACE_BT709).build(),
      ColorInfo.Builder().setColorRange(C.COLOR_RANGE_FULL).build()
    )) {
      val source = profile8(9).setInitializationData(listOf(record(1))).setColorInfo(color).build()
      output.format(source)
      assertEquals(source, target.formats.last())
      assertEquals(false, output.hasPqFallback)
    }
  }

  @Test fun rejectsConflictingMissingOrUnsupportedBases() {
    val target = RecordingTrackOutput()
    val output = DoviConvertingTrackOutput(target)
    val colour = ColorInfo.Builder().setColorTransfer(C.COLOR_TRANSFER_ST2084).build()
    val source = profile8(7).setColorInfo(colour).build()
    for (config in listOf(record(4), record(2), record(0), record(1).copyOf(4), record(1).apply { this[3] = 4 })) {
      output.baseRecords.matroska(7, config)
      output.format(source)
      assertEquals(source, target.formats.last())
      assertEquals(false, output.hasPqFallback)
    }
    output.baseRecords.reset()
    output.format(profile8(7).setInitializationData(listOf(record(4))).build())
    assertEquals(C.COLOR_TRANSFER_HLG, target.formats.last().colorInfo?.colorTransfer)
    assertTrue(target.formats.last().initializationData.isEmpty())
    val conflict = profile8(7).setInitializationData(listOf(record(1), record(2))).build()
    output.format(conflict)
    assertEquals(conflict, target.formats.last())
  }

  private fun box(type: String, payload: ByteArray): ByteArray {
    val size = 8 + payload.size
    return ByteBuffer.allocate(size).putInt(size).put(type.toByteArray()).put(payload).array()
  }

  private fun mp4Track(id: Int, version: Int, config: ByteArray): ByteArray {
    val tkhd = ByteBuffer.allocate(32).put(version.toByte()).putInt(12 + 8 * version, id)
    val entry = box("hvc1", ByteArray(78) + box("hvcC", ByteArray(23)) + config)
    val stsd = box("stsd", ByteBuffer.allocate(8).putInt(4, 1).array() + entry)
    return box("trak", box("tkhd", tkhd.array()) + stsd)
  }

  @Test fun mp4AndFragmentedMp4UseTrackIdsAndResetAtTheNextMovie() {
    val records = DvBaseRecords()
    val duplicate = box("dvvC", record(1)) + box("dvvC", record(4))
    val malformed = box("dvcC", record(1)).also { writeInt32Be(it, 0, Int.MAX_VALUE) }
    val tracks = mp4Track(12, 1, box("dvvC", record(4))) + mp4Track(2, 0, box("dvcC", record(1))) +
      mp4Track(4, 0, duplicate) + mp4Track(99, 1, malformed)
    val bytes = box("moov", tracks) + box("moov", ByteArray(0))
    val stream = bytes.inputStream()
    val data = DataReader { buffer, offset, len -> stream.read(buffer, offset, len) }
    val input = records.observe(DefaultExtractorInput(data, 0L, bytes.size.toLong()))
    val header = ByteArray(8)
    while (input.position < bytes.size - 8) {
      assertTrue(input.readFully(header, 0, 8, true))
      val type = String(header, 4, 4)
      if (type == "tkhd" || type == "stsd") {
        val atom = header.copyOf(ByteBuffer.wrap(header).int)
        input.readFully(atom, 8, atom.size - 8)
      }
    }
    assertEquals(C.COLOR_TRANSFER_HLG, records.transfer(profile8(12).build()))
    assertEquals(C.COLOR_TRANSFER_ST2084, records.transfer(profile8(2).build()))
    for (id in listOf(0, 1, 4, 99)) assertEquals(null, records.transfer(profile8(id).build()))
    assertTrue(input.readFully(header, 0, 8, true))
    assertEquals(null, records.transfer(profile8(12).build()))
    assertEquals(bytes.size.toLong(), input.position)
  }

  // The same two synthetic 10-bit HEVC pictures in three containers.
  // Only dvcC/dvvC carries the transfer. There are no Dolby RPU NALs in
  // these routing fixtures, so conversion must preserve every sample byte.
  @Test fun readsProfile84FromActualMedia3Extractors() {
    for (file in listOf("standard.mp4", "frag.mp4", "base.mkv")) {
      val original = extract(file, DvConversionMode.DISABLED)
      val base = extract(file, DvConversionMode.HEVC_STRIP)
      assertEquals(MimeTypes.VIDEO_DOLBY_VISION, original.formats.last().sampleMimeType)
      assertEquals(MimeTypes.VIDEO_H265, base.formats.last().sampleMimeType)
      assertEquals(C.COLOR_TRANSFER_HLG, base.formats.last().colorInfo?.colorTransfer)
      assertEquals(2, original.samples.size)
      assertEquals(original.samples.size, base.samples.size)
      original.samples.forEachIndexed { index, sample -> assertArrayEquals(sample, base.samples[index]) }
    }
  }

  // These FFmpeg fixtures have a single track, mdat before moov or
  // moof-relative offsets. Duplicating the stsd entry leaves samples intact.
  private fun secondDescription(bytes: ByteArray, compatibility: Int): ByteArray {
    val source = ByteBuffer.wrap(bytes.copyOf())
    val text = String(bytes, Charsets.ISO_8859_1)
    val stsd = text.indexOf("stsd") - 4
    val first = stsd + 16
    val length = source.getInt(first)
    val end = first + length
    val copy = bytes.copyOfRange(first, end)
    copy[text.indexOf("dvvC") + 8 - first] = (compatibility shl 4).toByte()
    source.putInt(stsd + 12, 2)
    for (type in listOf("moov", "trak", "mdia", "minf", "stbl", "stsd")) {
      val offset = text.indexOf(type) - 4
      source.putInt(offset, source.getInt(offset) + length)
    }
    return source.array().copyOfRange(0, end) + copy + bytes.copyOfRange(end, bytes.size)
  }

  @Test fun requiresConsistentBasesAcrossSampleDescriptions() {
    for (file in listOf("standard.mp4", "frag.mp4")) {
      val original = extract(file, DvConversionMode.DISABLED)
      val common = extract(file, DvConversionMode.HEVC_STRIP, 4)
      val conflict = extract(file, DvConversionMode.HEVC_STRIP, 1)
      assertEquals(MimeTypes.VIDEO_H265, common.formats.last().sampleMimeType)
      assertEquals(C.COLOR_TRANSFER_HLG, common.formats.last().colorInfo?.colorTransfer)
      assertEquals(MimeTypes.VIDEO_DOLBY_VISION, conflict.formats.last().sampleMimeType)
      for (output in listOf(common, conflict)) {
        assertEquals(original.samples.size, output.samples.size)
        original.samples.forEachIndexed { i, sample -> assertArrayEquals(sample, output.samples[i]) }
      }
    }
  }

  @Test fun profile8FallbackRemovesOneRpuPerPictureAndPreservesReorderedTimestamps() {
    val profiles = mapOf(
      "1" to C.COLOR_TRANSFER_ST2084,
      "2" to C.COLOR_TRANSFER_SDR,
      "4" to C.COLOR_TRANSFER_HLG,
      "dvb" to C.COLOR_TRANSFER_HLG
    )
    for ((id, transfer) in profiles) {
      val source = extract("rpu-$id.mp4", DvConversionMode.DISABLED)
      val base = extract("rpu-$id.mp4", DvConversionMode.HEVC_STRIP)
      assertEquals(MimeTypes.VIDEO_DOLBY_VISION, source.formats.last().sampleMimeType)
      val color = source.formats.last().colorInfo
      assertEquals("8.$id, $color", MimeTypes.VIDEO_H265, base.formats.last().sampleMimeType)
      val space = if (id == "2") C.COLOR_SPACE_BT709 else C.COLOR_SPACE_BT2020
      assertEquals(space, base.formats.last().colorInfo?.colorSpace)
      assertEquals(transfer, base.formats.last().colorInfo?.colorTransfer)
      assertEquals(24, source.samples.size)
      assertTrue(source.timestamps.zipWithNext().any { (a, b) -> a > b })
      assertEquals(source.timestamps, base.timestamps)
      source.samples.forEachIndexed { index, original ->
        val stripped = base.samples[index]
        assertArrayEquals(original.copyOf(stripped.size), stripped)
        val start = stripped.size
        assertArrayEquals(byteArrayOf(0, 0, 0, 1, 124, 1, 25), original.copyOfRange(start, start + 7))
      }
    }
  }

  @Test fun markedProfileSevenKeepsEveryBaseSampleAndReorderedTimestamp() {
    val folder = System.getenv("PLEAZYNG_P7_FIXTURES")
    org.junit.Assume.assumeTrue("Requires the two generated 24-picture clips", !folder.isNullOrBlank())
    for (kind in listOf("mel", "fel")) {
      val file = File(folder, "synthetic-p7-$kind.mp4")
      val input = file.readBytes()
      val native = extract(file.name, DvConversionMode.DISABLED, fixture = input)
      val base = extract(file.name, DvConversionMode.HEVC_STRIP, fixture = input)
      assertEquals(MimeTypes.VIDEO_DOLBY_VISION, native.formats.last().sampleMimeType)
      assertEquals("dvhe.07.06", native.formats.last().codecs)
      assertEquals(MimeTypes.VIDEO_H265, base.formats.last().sampleMimeType)
      assertEquals(C.COLOR_TRANSFER_ST2084, base.formats.last().colorInfo?.colorTransfer)
      assertEquals(24, native.samples.size)
      assertEquals(kind == "fel", native.timestamps.zipWithNext().any { (a, b) -> a > b })
      assertEquals(native.timestamps, base.timestamps)
      native.samples.forEachIndexed { index, original ->
        val stripped = base.samples[index]
        assertArrayEquals(original.copyOf(stripped.size), stripped)
        assertArrayEquals(byteArrayOf(0, 0, 0, 1, 126, 1), original.copyOfRange(stripped.size, stripped.size + 6))
      }
    }
  }

  private fun extract(
    file: String,
    mode: DvConversionMode,
    second: Int? = null,
    fixture: ByteArray? = null
  ): RecordingTrackOutput {
    val subtitles = DefaultSubtitleParserFactory()
    val extractor = when (file) {
      "standard.mp4", "rpu-1.mp4", "rpu-2.mp4", "rpu-4.mp4", "rpu-dvb.mp4",
      "synthetic-p7-fel.mp4", "synthetic-p7-mel.mp4" -> Mp4Extractor(subtitles)
      "frag.mp4" -> FragmentedMp4Extractor(subtitles)
      else -> ZlibMatroskaExtractor(subtitles, AssHandler())
    }
    val resource = if (file.startsWith("rpu-")) "/dv8-$file" else "/dv84-$file"
    val source = fixture
      ?: checkNotNull(javaClass.getResourceAsStream(resource)).use { it.readBytes() }
    val bytes = if (second == null) source else secondDescription(source, second)
    fun from(position: Long): DefaultExtractorInput {
      val stream = bytes.inputStream(position.toInt(), bytes.size - position.toInt())
      val data = DataReader { buffer, offset, len -> stream.read(buffer, offset, len) }
      return DefaultExtractorInput(data, position, bytes.size.toLong())
    }
    val wrapper = DoviExtractorWrapper(extractor, mode)
    val output = RecordingTrackOutput()
    wrapper.init(RecordingExtractorOutput(output))
    var input = from(0)
    val next = PositionHolder()
    try {
      repeat(64) {
        when (wrapper.read(input, next)) {
          Extractor.RESULT_END_OF_INPUT -> return output
          Extractor.RESULT_SEEK -> input = from(next.position)
        }
      }
      error("Extractor did not finish $file")
    } finally {
      wrapper.release()
    }
  }

  private fun activateProfile7(output: TrackOutput) {
    output.format(
      Format.Builder()
        .setSampleMimeType(MimeTypes.VIDEO_DOLBY_VISION)
        .setCodecs("dvhe.07.06")
        .build()
    )
  }

  private fun feed(output: TrackOutput, sample: ByteArray, flags: Int) {
    output.sampleData(ParsableByteArray(sample), sample.size, TrackOutput.SAMPLE_DATA_PART_MAIN)
    output.sampleMetadata(1, flags, sample.size, 0, null)
  }

  private fun supplementalSample(main: ByteArray, supplemental: ByteArray): ByteArray {
    val sample = ByteArray(4 + main.size + supplemental.size)
    writeInt32Be(sample, 0, main.size)
    main.copyInto(sample, destinationOffset = 4)
    supplemental.copyInto(sample, destinationOffset = 4 + main.size)
    return sample
  }

  private fun writeInt32Be(target: ByteArray, offset: Int, value: Int) {
    target[offset] = ((value ushr 24) and 0xFF).toByte()
    target[offset + 1] = ((value ushr 16) and 0xFF).toByte()
    target[offset + 2] = ((value ushr 8) and 0xFF).toByte()
    target[offset + 3] = (value and 0xFF).toByte()
  }

  private class RecordingTrackOutput : TrackOutput {
    val samples = mutableListOf<ByteArray>()
    val timestamps = mutableListOf<Long>()
    private val pending = ByteArrayOutputStream()

    val formats = mutableListOf<Format>()
    override fun format(format: Format) {
      formats.add(format)
    }

    override fun sampleData(
      input: DataReader,
      length: Int,
      allowEndOfInput: Boolean,
      sampleDataPart: Int
    ): Int {
      val buffer = ByteArray(length)
      val read = input.read(buffer, 0, length)
      if (read > 0) pending.write(buffer, 0, read)
      return read
    }

    override fun sampleData(data: ParsableByteArray, length: Int, sampleDataPart: Int) {
      val buffer = ByteArray(length)
      data.readBytes(buffer, 0, length)
      pending.write(buffer)
    }

    override fun sampleMetadata(
      timeUs: Long,
      flags: Int,
      size: Int,
      offset: Int,
      cryptoData: TrackOutput.CryptoData?
    ) {
      timestamps.add(timeUs)
      samples.add(pending.toByteArray())
      pending.reset()
    }
  }

  private class RecordingExtractor : Extractor {
    lateinit var output: ExtractorOutput
    var seekPosition = C.INDEX_UNSET.toLong()
    var seekTimeUs = C.TIME_UNSET
    var seekCount = 0

    override fun sniff(input: ExtractorInput): Boolean = true

    override fun init(output: ExtractorOutput) {
      this.output = output
    }

    override fun read(input: ExtractorInput, seekPosition: PositionHolder): Int = Extractor.RESULT_END_OF_INPUT

    override fun seek(position: Long, timeUs: Long) {
      seekCount++
      this.seekPosition = position
      seekTimeUs = timeUs
    }

    override fun release() = Unit
  }

  private class RecordingExtractorOutput(
    private val trackOutput: TrackOutput
  ) : ExtractorOutput {
    override fun track(id: Int, type: Int): TrackOutput = trackOutput
    override fun endTracks() = Unit
    override fun seekMap(seekMap: SeekMap) = Unit
  }
}
