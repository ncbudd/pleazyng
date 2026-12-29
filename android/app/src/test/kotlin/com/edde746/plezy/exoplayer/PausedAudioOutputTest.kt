package com.edde746.plezy.exoplayer

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class PausedAudioOutputTest {
  @Test fun retainedAndReplacedSinksNeverSeek() {
    val sink = PausedAudioOutput()
    sink.initialized()
    assertNull(sink.resumeTarget(4500, true))
    sink.initialized()
    sink.released(true)
    assertNull(sink.resumeTarget(4500, true))
    sink.released(true)
    sink.initialized()
    assertNull(sink.resumeTarget(4500, true))
  }

  @Test fun onlyTheLastReleaseCanReprimeOnceAtTheLatestPosition() {
    val sink = PausedAudioOutput()
    sink.initialized()
    sink.released(true)
    assertEquals(7999L, sink.resumeTarget(8000, true))
    assertNull(sink.resumeTarget(8000, true))
    sink.released(true)
    assertNull(sink.resumeTarget(8000, true))
  }

  @Test fun liveAndReplacedMediaDoNotInheritRecovery() {
    val sink = PausedAudioOutput()
    sink.initialized()
    sink.released(true)
    assertNull(sink.resumeTarget(4500, false))
    sink.initialized()
    sink.released(true)
    sink.clearIntent()
    assertNull(sink.resumeTarget(4500, true))
    sink.initialized()
    sink.released(true)
    assertNull(sink.resumeTarget(0, true))
    sink.initialized()
    sink.reset()
    sink.released(true)
    assertNull(sink.resumeTarget(4500, true))
  }
}
