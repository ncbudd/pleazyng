package com.edde746.plezy.exoplayer

import android.media.MediaCodecInfo.CodecCapabilities
import android.media.MediaCodecInfo.CodecProfileLevel
import androidx.media3.exoplayer.mediacodec.MediaCodecInfo
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35])
class VideoDecoderPreferenceTest {
  private fun decoder(name: String, hardware: Boolean) = MediaCodecInfo.newInstance(
    name, "video/avc", "video/avc", null, hardware, !hardware, hardware, false, false
  )

  @Test
  fun preferHdr10PlusWithinHardwareRetainsOriginalFallbacksAndSoftwareOverride() {
    val caps = CodecCapabilities().apply {
      profileLevels = arrayOf(CodecProfileLevel().apply { profile = CodecProfileLevel.HEVCProfileMain10HDR10Plus })
    }
    val capable = MediaCodecInfo.newInstance(
      "c2.vendor.dynamic", "video/hevc", "video/hevc", caps, true, false, true, false, false
    )
    val ordinary = decoder("c2.vendor.main10", true)
    val software = decoder("c2.android.hevc.decoder", true)
    val candidates = listOf(ordinary, software, capable)
    assertEquals(listOf(ordinary, capable, software), preferredVideoDecoders(candidates, true))
    assertEquals(listOf(capable, ordinary, software), preferredVideoDecoders(candidates, true, true))
    assertEquals(listOf(software), preferredVideoDecoders(candidates, false, true))
  }

  @Test
  fun preferHardwareKeepsRankAndRetainsSoftwareForFallback() {
    val software = decoder("c2.android.avc.decoder", true)
    val first = decoder("c2.qti.avc.decoder", true)
    val second = decoder("c2.vendor.avc.decoder", true)
    val otherSoftware = decoder("custom.software", false)
    val candidates = listOf(software, first, otherSoftware, second)

    assertEquals(listOf(first, second, software, otherSoftware), preferredVideoDecoders(candidates, true))
    assertEquals(listOf(software, otherSoftware), preferredVideoDecoders(candidates, false))
    assertEquals(listOf(software), preferredVideoDecoders(listOf(software), true))
  }
}
