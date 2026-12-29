// SPDX-License-Identifier: GPL-3.0-or-later
package com.edde746.plezy.exoplayer

import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaFormat
import java.nio.ByteBuffer
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class LinearP010OutputTest {
  private val info = MediaCodec.BufferInfo().apply { set(0, 72, 99, 0) }
  private val format = MediaFormat.createVideoFormat(MediaFormat.MIMETYPE_VIDEO_HEVC, 4, 4).apply {
    setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatYUVP010)
    setInteger(MediaFormat.KEY_STRIDE, 8)
    setInteger(MediaFormat.KEY_SLICE_HEIGHT, 6)
  }

  @Test fun alignedPlaneAndInclusiveCrop() {
    val full = checkNotNull(LinearP010Output.describe(format, info, 4, 4))
    val bytes = ByteBuffer.allocateDirect(info.size)
    val views = checkNotNull(full.storage.planes(bytes, full.region))
    assertEquals(48, views[0].remaining())
    assertEquals(24, views[1].remaining())
    format.setInteger(MediaFormat.KEY_CROP_LEFT, 2)
    format.setInteger(MediaFormat.KEY_CROP_TOP, 2)
    format.setInteger(MediaFormat.KEY_CROP_RIGHT, 3)
    format.setInteger(MediaFormat.KEY_CROP_BOTTOM, 3)
    val cropped = checkNotNull(LinearP010Output.describe(format, info, 2, 2))
    assertEquals(HdrAnalysisDecoder.Region(2, 2, 2, 2), cropped.region)
    assertNull(LinearP010Output.describe(format, info, 4, 4))
    format.setInteger(MediaFormat.KEY_SLICE_HEIGHT, 0)
    val unknown = checkNotNull(LinearP010Output.describe(format, info, 2, 2))
    assertNull(unknown.storage.planes(bytes, unknown.region))
  }

  @Test fun ambiguousOriginOrNonP010Format() {
    info.offset = 2
    assertNull(LinearP010Output.describe(format, info, 4, 4))
    info.offset = 0
    format.setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatYUV420Flexible)
    assertNull(LinearP010Output.describe(format, info, 4, 4))
  }
}
