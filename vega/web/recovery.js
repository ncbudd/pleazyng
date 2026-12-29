// One retry for a rejected format or decoder failure. The library owns the
// alternate URL. An arbitrary address never gets sent to a media server.
export function playWithRecovery({video, mediaURL, fallbackURL, current, source, onComplete, start, message}) {
  let attempt = 0;
  async function open(url, resume = 0) {
    const serial = ++attempt;
    const active = () => current() && serial === attempt;
    function fail(error) {
      if (!active()) return;
      const code = video.error?.code;
      if (serial === 1 && fallbackURL && fallbackURL !== url &&
          (code === 3 || code === 4 || error?.name === "NotSupportedError")) {
        const position = video.currentTime;
        message("Trying compatible video…");
        return open(fallbackURL, Number.isFinite(position) ? position : 0);
      }
      message("Playback failed.");
    }
    video.onended = () => { if (active() && video.ended) onComplete?.(); };
    video.onerror = fail;
    video.onloadedmetadata = () => {
      if (active() && resume > 0 && video.duration > resume && Number.isFinite(video.duration))
        video.currentTime = resume;
    };
    source(url);
    video.src = url;
    try {
      await video.play();
    } catch (error) {
      return fail(error);
    }
    if (active()) {
      if (serial > 1) message("Using compatibility playback.");
      start();
    }
  }
  return open(mediaURL);
}
