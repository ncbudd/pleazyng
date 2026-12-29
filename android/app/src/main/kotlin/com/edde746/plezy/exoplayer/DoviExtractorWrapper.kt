package com.edde746.plezy.exoplayer

import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.Format
import androidx.media3.common.MimeTypes
import androidx.media3.common.PlaybackException
import androidx.media3.common.util.UnstableApi
import androidx.media3.extractor.Extractor
import androidx.media3.extractor.ExtractorInput
import androidx.media3.extractor.ExtractorOutput
import androidx.media3.extractor.PositionHolder
import androidx.media3.extractor.SeekMap
import androidx.media3.extractor.TrackOutput
import androidx.media3.extractor.mp4.FragmentedMp4Extractor
import androidx.media3.extractor.mp4.Mp4Extractor

/**
 * ExtractorOutput wrapper that intercepts video track creation
 * to insert DoviConvertingTrackOutput for DV processing.
 * Shared by DoviExtractorWrapper for both MP4 and MKV containers.
 */
@OptIn(UnstableApi::class)
class DoviExtractorOutputWrapper(
  private val delegate: ExtractorOutput,
  private val dvMode: DvConversionMode,
  private val emitLog: ((String, String, String) -> Unit)?,
  private val onVideoTrackWrapped: (DoviConvertingTrackOutput) -> Unit
) : ExtractorOutput {
  private val trackOutputs = mutableListOf<DoviConvertingTrackOutput>()

  internal var generateHdr10Plus = false
  internal var autoRoute: DvFormatRoute? = null
  fun resetTracks() = trackOutputs.forEach { it.resetAnalysis() }
  fun endTracksAnalysis() = trackOutputs.forEach { it.endAnalysis() }

  override fun track(id: Int, type: Int): TrackOutput {
    val original = delegate.track(id, type)
    if (type == C.TRACK_TYPE_VIDEO) {
      return DoviConvertingTrackOutput(original, dvMode, emitLog).also {
        it.generateHdr10Plus = generateHdr10Plus
        it.autoRoute = autoRoute
        trackOutputs.add(it)
        onVideoTrackWrapped(it)
      }
    }
    return original
  }

  override fun endTracks() = delegate.endTracks()
  override fun seekMap(seekMap: SeekMap) = delegate.seekMap(seekMap)
}

/**
 * Extractor decorator for Mp4/FragmentedMp4 containers.
 * Wraps the video TrackOutput with DoviConvertingTrackOutput to perform
 * DV Profile 7 → 8.1 conversion via inline NAL processing.
 */
@OptIn(UnstableApi::class)
class DoviExtractorWrapper(
  private val delegate: Extractor,
  private val dvMode: DvConversionMode = DvConversionMode.HEVC_STRIP,
  private val emitLog: ((String, String, String) -> Unit)? = null
) : Extractor {

  // Only the extractor selected by sniffing reaches init. Publish immutable
  // snapshots so the player thread never iterates the extractor's mutable list.
  private val baseRecords = DvBaseRecords()
  private val mp4 = delegate is Mp4Extractor || delegate is FragmentedMp4Extractor
  private var source: ExtractorInput? = null
  private var observed: ExtractorInput? = null
  internal var onSelected: ((DoviExtractorWrapper) -> Unit)? = null
  internal var initialBufferMs = 0
  internal var contentFrameRate = -1f

  @Volatile private var tracks = emptyList<DoviConvertingTrackOutput>()

  // Codec selection runs on the playback thread. Use the published snapshot
  // and avoid accessing ExoPlayer's application-thread format properties.
  internal fun hasPqFallback(): Boolean = tracks.singleOrNull()?.hasPqFallback == true

  internal fun selectedTrack(id: String?): DoviConvertingTrackOutput? {
    val snapshot = tracks
    return if (id == null) {
      snapshot.singleOrNull()
    } else {
      snapshot.singleOrNull { it.formatId == id } ?: snapshot.singleOrNull()?.takeIf { it.formatId == null }
    }
  }
  internal var generateHdr10Plus = false
  internal var autoRoute: DvFormatRoute? = null
  private var outputWrapper: DoviExtractorOutputWrapper? = null

  override fun sniff(input: ExtractorInput): Boolean = delegate.sniff(input)

  override fun init(output: ExtractorOutput) {
    tracks = emptyList()
    baseRecords.reset()
    if (delegate is ZlibMatroskaExtractor) delegate.onDolbyConfig = baseRecords::matroska
    onSelected?.invoke(this)
    val wrapper = DoviExtractorOutputWrapper(output, dvMode, emitLog) {
      it.baseRecords = baseRecords
      it.initialBufferMs = initialBufferMs
      it.contentFrameRate = contentFrameRate
      initialBufferMs = 0
      tracks = tracks + it
    }
    wrapper.generateHdr10Plus = generateHdr10Plus
    wrapper.autoRoute = autoRoute
    outputWrapper = wrapper
    delegate.init(wrapper)
  }

  override fun read(input: ExtractorInput, seekPosition: PositionHolder): Int {
    if (mp4 && source !== input) {
      source = input
      observed = baseRecords.observe(input)
    }
    val result = delegate.read(observed ?: input, seekPosition)
    if (result == Extractor.RESULT_END_OF_INPUT) outputWrapper?.endTracksAnalysis()
    return result
  }

  override fun seek(position: Long, timeUs: Long) {
    outputWrapper?.resetTracks()
    delegate.seek(position, timeUs)
  }

  override fun release() {
    outputWrapper?.resetTracks()
    if (delegate is ZlibMatroskaExtractor) delegate.onDolbyConfig = null
    outputWrapper = null
    source = null
    observed = null
    baseRecords.reset()
    tracks = emptyList()
    delegate.release()
  }
}

@OptIn(UnstableApi::class)
internal data class DvRetry(val profile: Int, val next: DvConversionMode) {
  companion object {
    fun acceptsError(code: Int, format: Format?): Boolean {
      val firstDecoderError = PlaybackException.ERROR_CODE_DECODER_INIT_FAILED
      val lastDecoderError = PlaybackException.ERROR_CODE_DECODING_FORMAT_UNSUPPORTED
      val decoderError = code in firstDecoderError..lastDecoderError
      return decoderError && MimeTypes.isVideo(format?.sampleMimeType)
    }
  }
}

/** Re-evaluate each sample description. A decoder advertising P7 can
 * have a different P8 limit. Native P8 does not require the RPU converter. */
@OptIn(UnstableApi::class)
internal class DvFormatRoute(
  private val nativeOutput: Boolean,
  private val converter: Boolean,
  private val retries: Map<Int, DvConversionMode>,
  private val fits: (Int, Int, Format) -> Boolean
) {
  companion object {
    const val PROFILE_7 = 7
    const val PROFILE_8 = 8
    private val codec = Regex("""(?:dvhe|dvh1)\.(07|08)\.([0-9]{2})""", RegexOption.IGNORE_CASE)
    fun profile(codecs: String?) = codec.matchEntire(codecs.orEmpty())?.groupValues?.get(1)?.toInt()
    fun convertedProfile(codecs: String?, transfer: Int?, mode: DvConversionMode): Int? {
      val profile = profile(codecs)
      val compatible = when (transfer) {
        C.COLOR_TRANSFER_ST2084, C.COLOR_TRANSFER_HLG, C.COLOR_TRANSFER_SDR -> true
        else -> false
      }
      return when {
        mode == DvConversionMode.DISABLED -> null
        profile == PROFILE_7 && transfer == C.COLOR_TRANSFER_ST2084 -> PROFILE_7
        profile == PROFILE_8 && mode == DvConversionMode.HEVC_STRIP && compatible -> PROFILE_8
        else -> null
      }
    }
  }

  fun mode(format: Format): DvConversionMode {
    val match = codec.matchEntire(format.codecs.orEmpty())
    if (match == null || format.drmInitData != null) return DvConversionMode.DISABLED
    val profile = match.groupValues[1].toInt()
    val level = match.groupValues[2].toInt()
    val retry = retries[profile]
    return when {
      !nativeOutput || retry == DvConversionMode.HEVC_STRIP -> DvConversionMode.HEVC_STRIP
      retry == null && fits(profile, level, format) -> DvConversionMode.DISABLED
      else -> compatible(profile, level, format)
    }
  }

  private fun compatible(profile: Int, level: Int, format: Format): DvConversionMode {
    if (profile == PROFILE_7 && converter && fits(PROFILE_8, level, format)) return DvConversionMode.DV81
    return DvConversionMode.HEVC_STRIP
  }

  // Calculate against the source description before a P7 -> P8 rewrite.
  // P8 with unknown base compatibility must go to the in-app renderer.
  fun retry(format: Format, selected: DvConversionMode, transfer: Int?): DvRetry? {
    val profile = convertedProfile(format.codecs, transfer, DvConversionMode.HEVC_STRIP)
    if (profile == null || format.drmInitData != null || selected == DvConversionMode.HEVC_STRIP) return null
    val next = if (selected == DvConversionMode.DV81) {
      DvConversionMode.HEVC_STRIP
    } else {
      compatible(profile, format.codecs.orEmpty().takeLast(2).toInt(), format)
    }
    return DvRetry(profile, next)
  }
}
