package com.edde746.plezy.exoplayer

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
    if (!paused && !awaitingProgress && mediaUs != Long.MIN_VALUE && raw > 0) {
      mediaUs = estimate(raw)
      rawUs = raw
    }
    speed = newSpeed
  }

  private fun estimate(raw: Long) = mediaUs + ((raw - rawUs) * speed).toLong()

  fun position(delegate: Long, raw: Long): Long {
    if (paused || delegate == Long.MIN_VALUE || mediaUs == Long.MIN_VALUE) return delegate
    // A retained track can jump on its first timestamp after pause. Never
    // extrapolate across that gap. Wait for Media3 to confirm audio progress
    // before enabling the large-frame workaround again.
    if (awaitingProgress) {
      if (resumePositionUs == Long.MIN_VALUE || delegate < resumePositionUs) resumePositionUs = delegate
      if (delegate > resumePositionUs && raw > 0) {
        mediaUs = delegate
        rawUs = raw
        awaitingProgress = false
      }
      return delegate
    }
    if (raw <= 0) return delegate
    val expected = estimate(raw)
    return if (expected > delegate + 30_000) expected else delegate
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
