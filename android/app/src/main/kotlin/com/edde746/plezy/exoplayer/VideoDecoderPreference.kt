package com.edde746.plezy.exoplayer

import android.media.MediaCodecInfo.CodecProfileLevel
import androidx.media3.exoplayer.mediacodec.MediaCodecInfo
import com.edde746.plezy.shared.MediaCodecQuery

/** Media3 has already filtered for secure/tunneled playback. Keep rank within each capability group. */
internal fun preferredVideoDecoders(
  candidates: List<MediaCodecInfo>,
  hardwareDecoding: Boolean,
  preferHdr10Plus: Boolean = false
): List<MediaCodecInfo> {
  val (hardware, software) = candidates.partition {
    it.hardwareAccelerated && !MediaCodecQuery.isSoftwareCodecName(it.name)
  }
  if (!hardwareDecoding) return software
  val ranked = if (preferHdr10Plus) hardware.sortedByDescending { codec ->
    codec.profileLevels.any { it.profile == CodecProfileLevel.HEVCProfileMain10HDR10Plus }
  } else hardware
  return ranked + software
}
