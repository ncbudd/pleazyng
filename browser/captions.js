// SPDX-License-Identifier: GPL-3.0-or-later
import { fileControl } from "./remote-file.js";
import { parseSubtitles } from "../harmonyos/entry/src/main/ets/pages/SubtitleText.ts";

export function captions(parent, video, screen, local = true) {
  const box = document.createElement("details");
  box.innerHTML = '<summary>Subtitles</summary><label>Open SRT, WebVTT, SSA or ASS<input type="file" id="caption-file" accept=".srt,.vtt,.ass,.ssa"></label>' +
    '<label>Delay in seconds <input type="number" min="-60" max="60" step="0.1" value="0"></label>' +
    '<button disabled>Remove subtitles</button><div role="status"></div>';
  parent.append(box);
  const [input, delay] = box.querySelectorAll("input");
  const status = box.querySelector("div"), clear = box.querySelector("button");
  const overlay = document.createElement("div");
  overlay.id = "captions";
  screen.append(overlay);
  let track, active = [], serial = 0;
  function reset() {
    serial++;
    delay.onchange = null;
    if (track) for (const cue of active) track.removeCue(cue);
    active = [];
    clear.disabled = true;
    status.textContent = overlay.textContent = "";
  }

  const cancel = fileControl(box, input, status, "caption", local, async file => {
    if (!video.currentSrc) { status.textContent = "Open a video first."; return; }
    reset();
    const version = serial;
    try {
      if (file.size > 2*1024*1024) throw new Error("Caption limit");
      const text = await file.text();
      if (version !== serial) return;
      const rows = parseSubtitles(text);
      if (!track) {
        track = video.addTextTrack("metadata","Local subtitles");
        track.mode = "hidden";
        track.oncuechange = () => {
          overlay.textContent = Array.from(track.activeCues ?? []).slice(-3).map(cue => cue.text).join("\n");
        };
      }
      function populate() {
        if (serial !== version) return;
        for (const cue of active) track.removeCue(cue);
        overlay.textContent = "";
        active = [];
        const offset = Math.max(-60, Math.min(60,Number(delay.value) || 0));
        for (const {begin,end,body} of rows) {
          if (end + offset <= 0) continue;
          const cue = new VTTCue(Math.max(0,begin+offset),end+offset,body);
          track.addCue(cue);
          active.push(cue);
        }
        clear.disabled = false;
        status.textContent = active.length + " captions loaded";
      }
      delay.onchange = populate;
      populate();
    } catch {
      if (version !== serial) return;
      reset();
      status.textContent = "Choose a UTF-8 SRT, WebVTT, SSA or ASS file up to 2 MiB.";
    }
  });
  clear.onclick = () => { cancel(); reset(); };
  video.addEventListener("emptied", clear.onclick);
}
