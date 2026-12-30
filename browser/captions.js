// SPDX-License-Identifier: GPL-3.0-or-later
import { fileControl } from "./remote-file.js";
// Render sidecar captions as plain text above the main picture. The same
// overlay stays visible when the optional SDR processing canvas is active.
function seconds(s) {
  const fields = s.replace(",",".").split(":").map(Number);
  if (fields.length === 2) fields.unshift(0);
  return fields[1] < 60 && fields[2] < 60 ? 3600*fields[0] + 60*fields[1] + fields[2] : NaN;
}
function parse(text) {
  const cues = [];
  const timing = /^((?:\d{1,3}:)?\d{2}:\d{2}[.,]\d{3})\s+-->\s+((?:\d{1,3}:)?\d{2}:\d{2}[.,]\d{3})(?:[ \t].*)?$/;
  for (const block of text.replace(/^\uFEFF/,"").replace(/\r\n?/g,"\n").split(/\n[ \t]*\n/)) {
    const lines = block.trim().split("\n");
    if (/^(WEBVTT|NOTE|STYLE|REGION)(?:\s|$)/.test(lines[0])) continue;
    if (!lines[0].includes("-->")) lines.shift();
    const match = timing.exec(lines.shift() ?? "");
    if (!match) continue;
    const begin = seconds(match[1]), end = seconds(match[2]);
    const body = lines.join("\n").replace(/<[^>\n]{1,256}>/g,"").replace(/&lt;/g,"<")
      .replace(/&gt;/g,">").replace(/&amp;/g,"&").trim();
    if (begin < end && end <= 604800 && body && body.length <= 4096) cues.push({begin,end,body});
    if (cues.length > 20000) throw new Error("Too many captions");
  }
  if (!cues.length) throw new Error("No captions");
  return cues;
}

export function captions(parent, video, screen, local = true) {
  const box = document.createElement("details");
  box.innerHTML = '<summary>Subtitles</summary><label>Open SRT or WebVTT<input type="file" id="caption-file" accept=".srt,.vtt"></label>' +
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
      const rows = parse(text);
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
      status.textContent = "Choose a UTF-8 SRT or WebVTT file up to 2 MiB.";
    }
  });
  clear.onclick = () => { cancel(); reset(); };
  video.addEventListener("emptied", clear.onclick);
}
