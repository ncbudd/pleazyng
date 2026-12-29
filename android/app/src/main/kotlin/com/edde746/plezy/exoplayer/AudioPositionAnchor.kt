package com.edde746.plezy.exoplayer

private const val POSITION_TOLERANCE_US = 30_000L

/** Maps raw AudioTrack time to media time between large, bursty audio writes. */
internal class AudioPositionAnchor {
  private var speed = 1.0f
  private var mediaUs = Long.MIN_VALUE
  private var rawUs = 0L
  private var paused = false
  private var awaitingProgress = false
  private var resumePositionUs = Long.MIN_VALUE

  fun start(presentationTimeUs: Long) {
    mediaUs = presentationTimeUs
    rawUs = 0L
  }

  fun pause() {
    paused = true
  }

  fun play() {
    if (!paused) return
    paused = false
    awaitingProgress = true
    resumePositionUs = Long.MIN_VALUE
  }

  fun changeSpeed(newSpeed: Float, raw: Long) {
    val tracking = !paused && !awaitingProgress && mediaUs != Long.MIN_VALUE
    if (tracking && raw > 0) {
      mediaUs = estimate(raw)
      rawUs = raw
    }
    speed = newSpeed
  }

  private fun estimate(raw: Long) = mediaUs + ((raw - rawUs) * speed).toLong()

  fun position(delegate: Long, raw: Long): Long {
    if (paused || delegate == Long.MIN_VALUE || mediaUs == Long.MIN_VALUE) return delegate
    return if (awaitingProgress) {
      confirmProgress(delegate, raw)
      delegate
    } else {
      val expected = if (raw > 0) estimate(raw) else delegate
      if (expected > delegate + POSITION_TOLERANCE_US) expected else delegate
    }
  }

  private fun confirmProgress(delegate: Long, raw: Long) {
    // A retained track can jump on its first timestamp after pause. Never
    // extrapolate across that gap. Wait for Media3 to confirm audio progress
    // before enabling the large-frame workaround again.
    if (resumePositionUs == Long.MIN_VALUE || delegate < resumePositionUs) resumePositionUs = delegate
    if (delegate > resumePositionUs && raw > 0) {
      mediaUs = delegate
      rawUs = raw
      awaitingProgress = false
    }
  }

  fun flush() {
    mediaUs = Long.MIN_VALUE
    rawUs = 0L
    awaitingProgress = false
  }

  fun reset() {
    flush()
    paused = false
    speed = 1.0f
  }
}
