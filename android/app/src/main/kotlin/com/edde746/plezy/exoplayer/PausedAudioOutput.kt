package com.edde746.plezy.exoplayer

/**
 * Media3 constructs a new AudioTrackConfig for the release callback. Accounting
 * belongs to the player, including when a seek parks an output for reuse.
 * A late release of the previous sink must not invalidate its replacement.
 */
internal class PausedAudioOutput {
  private var outputs = 0
  private var lost = false

  fun initialized() {
    ++outputs
    lost = false
  }

  fun released(paused: Boolean) {
    if (outputs == 0) return
    --outputs
    if (outputs == 0 && paused) lost = true
  }

  fun clearIntent() {
    lost = false
  }

  fun reset() {
    outputs = 0
    lost = false
  }

  fun resumeTarget(positionMs: Long, eligible: Boolean): Long? {
    val restore = lost && eligible && positionMs > 0L
    lost = false
    // Media3 elides a seek within the same millisecond. Use the previous
    // millisecond to re-prime both renderers without skipping dialogue.
    return if (restore) positionMs - 1L else null
  }
}
