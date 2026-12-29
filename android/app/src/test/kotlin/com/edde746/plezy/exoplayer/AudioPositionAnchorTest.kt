package com.edde746.plezy.exoplayer

import org.junit.Assert.assertEquals
import org.junit.Test

class AudioPositionAnchorTest {
  private val anchor = AudioPositionAnchor().apply { start(1_000_000L) }

  @Test fun largeAudioFramesStillUseTheRawClockBetweenWrites() {
    assertEquals(1_000_000L, anchor.position(1_000_000L, 30_000L))
    assertEquals(1_100_000L, anchor.position(1_000_000L, 100_000L))
    anchor.changeSpeed(1.5f, 100_000L)
    assertEquals(1_250_000L, anchor.position(1_120_000L, 200_000L))
  }

  @Test fun retainedOutputCannotAdvanceVideoDuringPauseOrBeforeAudioStarts() {
    anchor.pause()
    assertEquals(1_200_000L, anchor.position(1_200_000L, 900_000L))
    anchor.play()
    assertEquals(Long.MIN_VALUE, anchor.position(Long.MIN_VALUE, 1_000_000L))
    assertEquals(1_200_000L, anchor.position(1_200_000L, 200_000L))
    assertEquals(1_200_000L, anchor.position(1_200_000L, 2_300_000L))
    assertEquals(1_210_000L, anchor.position(1_210_000L, 2_310_000L))
    anchor.play()
    assertEquals(1_310_000L, anchor.position(1_210_000L, 2_410_000L))
  }

  @Test fun resetOutputAndSpeedChangeDuringPauseUseFreshPositions() {
    anchor.pause()
    anchor.changeSpeed(2f, 3_000_000L)
    anchor.play()
    assertEquals(1_300_000L, anchor.position(1_300_000L, 0L))
    assertEquals(1_310_000L, anchor.position(1_310_000L, 5_000L))
    assertEquals(1_410_000L, anchor.position(1_310_000L, 55_000L))
    anchor.flush()
    anchor.start(5_000_000L)
    assertEquals(5_200_000L, anchor.position(5_000_000L, 100_000L))
    anchor.reset()
    anchor.start(0)
    assertEquals(100_000L, anchor.position(0L, 100_000L))
  }
}
