package com.edde746.plezy.exoplayer

import androidx.media3.common.C
import androidx.media3.extractor.Extractor
import androidx.media3.extractor.ExtractorInput
import androidx.media3.extractor.ExtractorOutput
import androidx.media3.extractor.PositionHolder
import androidx.media3.extractor.SeekMap
import androidx.media3.extractor.TrackOutput

/**
 * ExtractorOutput wrapper that intercepts video track creation
 * to insert DoviConvertingTrackOutput for DV processing.
 * Shared by DoviExtractorWrapper for both MP4 and MKV containers.
 */
class DoviExtractorOutputWrapper(
  private val delegate: ExtractorOutput,
  private val dvMode: DvConversionMode,
  private val emitLog: ((String, String, String) -> Unit)?,
  private val onVideoTrackWrapped: (DoviConvertingTrackOutput) -> Unit
) : ExtractorOutput {
  private val trackOutputs = mutableListOf<DoviConvertingTrackOutput>()

  internal var generateHdr10Plus = false
  fun resetTracks() = trackOutputs.forEach { it.resetAnalysis() }
  fun endTracksAnalysis() = trackOutputs.forEach { it.endAnalysis() }

  override fun track(id: Int, type: Int): TrackOutput {
    val original = delegate.track(id, type)
    if (type == C.TRACK_TYPE_VIDEO) {
      return DoviConvertingTrackOutput(original, dvMode, emitLog).also {
        it.generateHdr10Plus = generateHdr10Plus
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
class DoviExtractorWrapper(
  private val delegate: Extractor,
  private val dvMode: DvConversionMode = DvConversionMode.HEVC_STRIP,
  private val emitLog: ((String, String, String) -> Unit)? = null
) : Extractor {

  @Volatile var doviTrackOutput: DoviConvertingTrackOutput? = null
    private set
  internal var generateHdr10Plus = false
  private var outputWrapper: DoviExtractorOutputWrapper? = null

  override fun sniff(input: ExtractorInput): Boolean = delegate.sniff(input)

  override fun init(output: ExtractorOutput) {
    val wrapper = DoviExtractorOutputWrapper(output, dvMode, emitLog) { doviTrackOutput = it }
    wrapper.generateHdr10Plus = generateHdr10Plus
    outputWrapper = wrapper
    delegate.init(wrapper)
  }

  override fun read(input: ExtractorInput, seekPosition: PositionHolder): Int {
    val result = delegate.read(input, seekPosition)
    if (result == Extractor.RESULT_END_OF_INPUT) outputWrapper?.endTracksAnalysis()
    return result
  }

  override fun seek(position: Long, timeUs: Long) {
    outputWrapper?.resetTracks()
    delegate.seek(position, timeUs)
  }

  override fun release() {
    outputWrapper?.resetTracks()
    outputWrapper = null
    delegate.release()
  }
}
