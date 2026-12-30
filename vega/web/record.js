// SPDX-License-Identifier: GPL-3.0-or-later
import { mediaPlaylist } from "./hls.js";

// Keep room for the remuxed copy. A stopped raw stream can end between
// packets. A stopped HLS stream can only publish fully downloaded segments.
const packet = 188;
const limit = Math.floor(32 * 1024 * 1024 / packet) * packet;

function wait(ms, signal) {
  return new Promise((resolve, reject) => {
    const cancel = () => { clearTimeout(timer); reject(signal.reason); };
    const timer = setTimeout(() => {
      signal.removeEventListener("abort", cancel);
      resolve();
    }, ms);
    if (signal.aborted) cancel();
    else signal.addEventListener("abort", cancel, {once:true});
  });
}

export async function recordingWindow(delay, minutes, signal, countdown) {
  if (!Number.isInteger(delay) || delay < 0 || delay > 1440 || ![1,5,15,30].includes(minutes))
    throw new Error("Invalid recording time");
  const start = Date.now() + delay*60000;
  const end = start + minutes*60000;
  while (Date.now() < start) {
    const remaining = start - Date.now();
    countdown(Math.ceil(remaining/1000));
    await wait(Math.min(remaining,1000), signal);
  }
  if (signal.aborted || Date.now() >= end) throw new Error("Recording window closed");
  return end - Date.now();
}

async function read(url, signal, max, onData, direct = false) {
  const response = await fetch(url, {signal, credentials:"omit", referrerPolicy:"no-referrer",
    redirect:"error", cache:"no-store"});
  const reader = response.body?.getReader();
  if (!reader) throw new Error("Missing stream");
  let size = 0;
  try {
    if (response.status !== 200) throw new Error("Unavailable");
    const length = response.headers.get("content-length");
    if (!direct && Number(length) > max) throw new Error("Object too large");
    while (!signal.aborted) {
      const {value,done} = await reader.read();
      if (done) {
        if (length !== null && !response.headers.has("content-encoding") && size !== Number(length))
          throw new Error("Interrupted capture");
        return;
      }
      if (!direct && size + value.length > max) throw new Error("Object too large");
      const block = value.subarray(0, max-size);
      onData(block);
      size += block.length;
      if (direct && size === max) return;
    }
    throw signal.reason;
  } finally {
    await reader.cancel().catch(() => {});
  }
}

function validate(data) {
  for (let i=0; i<data.length; i+=packet) {
    const af = (data[i+3] >> 4) & 3;
    if (data[i] !== 0x47 || data[i+1] & 0x80 || data[i+3] & 0xc0 || !af ||
        (af === 2 && data[i+4] !== 183) || (af === 3 && data[i+4] > 182))
      throw new Error("Invalid TS packet");
  }
}

export async function capture(item, control, progress, duration = 30*60000) {
  const url = new URL(item.url);
  if (item.kind !== "media" || url.protocol !== "https:" || url.username || url.password ||
      url.search || url.hash || !/\.(ts|m3u8)$/i.test(url.pathname)) throw new Error("Select a public TS or HLS stream");
  const signal = control.signal, parts = [];
  let size = 0;
  function append(data) {
    validate(data);
    parts.push(data);
    size += data.length;
    progress(size);
  }
  try {
    if (/\.ts$/i.test(url.pathname)) {
      let tail = new Uint8Array();
      await read(url.href, signal, limit, block => {
        const data = new Uint8Array(tail.length + block.length);
        data.set(tail);
        data.set(block, tail.length);
        const full = data.length - data.length % packet;
        tail = data.slice(full);
        if (full) append(data.subarray(0,full));
      }, true);
      if (tail.length && !signal.aborted) throw new Error("Interrupted capture");
    } else {
      let next, stale = 0;
      while (!signal.aborted) {
        const playlist = [];
        await read(url.href, signal, 256*1024, chunk => playlist.push(chunk));
        const text = new TextDecoder("utf-8",{fatal:true}).decode(await new Blob(playlist).arrayBuffer());
        const list = mediaPlaylist(text, url, next);
        progress(size);
        if (list.segments.length) stale = 0;
        else if (++stale > 8) throw new Error("Playlist stalled");
        next = list.next;
        for (const segment of list.segments) {
          if (signal.aborted || segment.duration > duration) { duration = 0; break; }
          const chunks = [];
          await read(segment.url, signal, 16*1024*1024, chunk => {
            chunks.push(chunk);
            progress(size);
          });
          const blob = new Blob(chunks);
          if (!blob.size || blob.size % packet) throw new Error("Partial segment");
          if (size + blob.size > limit) { duration = 0; break; }
          append(new Uint8Array(await blob.arrayBuffer()));
          duration -= segment.duration;
        }
        if (list.ended || !duration || size === limit || signal.aborted) break;
        await wait(Math.min(10000,list.target*500),signal);
      }
    }
  } catch (error) {
    if (!signal.aborted || signal.reason !== "save") throw error;
  }
  if (signal.aborted && signal.reason !== "save") throw new Error("Discarded");
  if (size < packet * 10) throw new Error("Empty recording");
  return new Blob(parts,{type:"video/mp2t"});
}
