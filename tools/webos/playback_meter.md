# LG playback measurements

Use a workstation with Python 3.10+ on Linux and an existing verified developer SSH connection to the TV. This diagnostic is for developer TVs exposing the LG decoder and picture processor status files. No app installation or TV settings changes are required.

    umask 077
    python3 tools/webos/playback_meter.py session.jsonl --target my-lg-tv --minutes 60

Use a fresh filename for every session. Run from a terminal that stays open, or a transient user service with a matching runtime limit. The process exits at the time limit. Stop early with Ctrl+C or stop the transient service. If the address has changed, use --host-alias only for a previously verified key for this same TV.

Play a scene with motion for at least 30 seconds without pausing or seeking. Note the time of any visible artifact. For comparison replay the same segment with the same source version, framing, subtitles and picture profile, changing one variable per run. Switch back to HDMI whenever convenient. The workstation keeps the recording.

    python3 tools/webos/playback_meter.py session.jsonl

The report groups contiguous decoder samples. Each line of the raw log has a UTC timestamp. The monitor checks the foreground app every three seconds while idle and records an idle heartbeat roughly once a minute. During Pleazyng use it polls about once per second and requests picture settings every ten polls. It omits media identifiers, pixels, audio, other app names and addresses. A disconnect starts a new interval after reconnect. Multiple decoder instances are left unattributed. Foreground app and decoder identity are sampled separately, so disregard transitions and previews when comparing clips.

- Compare decoded frames per second over a steady segment with the nominal numerator divided by denominator. This measures decoder throughput, not panel refresh. Buffering, pauses and seeks can all stop the counter. A zero-progress interval alone cannot establish a stall.
- Counter increases apply only to intervals with both endpoints available. Missing values are unknown. Last values may include activity before recording started. A hardware decoder reporting zero drops does not prove every frame reached the display.
- Container dimensions, codec crop margins and picture processor rectangles describe different stages. A full output rectangle can contain letterboxing.
- A motion slider does not establish the selected TruMotion mode. Missing mode means unknown. Decoder counters cannot measure perceived blur, ghosting, panel processing or source compression artifacts directly.
