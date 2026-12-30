// SPDX-License-Identifier: GPL-3.0-or-later
// The media store contains user-selected downloads and has no addresses, auth
// headers, cookies or persistent file handles. Blob URLs last one playback.
import { capture, recordingWindow } from "./record.js";

const fileLimit = 64 * 1024 * 1024;
const totalLimit = fileLimit * 4;
const direct = /\.(?:mp4|webm|m4a|m4b|ogg|mp3|flac|wav|opus|aac)$/i;

export async function fetchFile(row, signal, progress, expected = 0) {
  const url = new URL(row.url);
  if (row.kind !== "media" || url.protocol !== "https:" || url.username || url.password ||
      url.search || url.hash || !direct.test(url.pathname)) throw new Error("Select a public audio or video file.");
  const response = await fetch(url.href, {
    credentials:"omit", referrerPolicy:"no-referrer", redirect:"error", cache:"no-store", signal,
  });
  const reader = response.body?.getReader();
  if (!reader) throw new Error("No media data");
  const declared = Number(response.headers.get("Content-Length"));
  const type = response.headers.get("Content-Type")?.split(";")[0].toLowerCase().trim() || "";
  const chunks = [];
  let size = 0;
  try {
    if (response.status !== 200 || declared > fileLimit || (expected && expected !== declared) ||
        (type && type !== "application/octet-stream" && !/^(audio|video)\//.test(type)))
      throw new Error("Unsupported file");
    for (;;) {
      const {value, done} = await reader.read();
      if (done) break;
      size += value.byteLength;
      if (size > (expected || fileLimit)) throw new Error("File too large");
      chunks.push(new Blob([value]));
      progress(size);
    }
    if (!size || (declared && size !== declared)) throw new Error("Incomplete file");
    signal.throwIfAborted();
    return new Blob(chunks, {type});
  } finally {
    await reader.cancel().catch(() => {});
  }
}

export function openFiles() {
  return new Promise((resolve, reject) => {
    const request = indexedDB.open("pleazyng.offline", 2);
    request.onerror = () => reject(request.error);
    request.onupgradeneeded = event => {
      request.result.createObjectStore("subscriptions", {keyPath:"key"});
      request.result.createObjectStore("allowances");
      if (event.oldVersion < 1) request.result.createObjectStore("media", {keyPath:"id", autoIncrement:true});
    };
    request.onsuccess = () => {
      const db = request.result;
      db.onversionchange = () => db.close();
      function transaction(mode, run, stores = ["media"]) {
        return new Promise((ok, fail) => {
          const tx = db.transaction(stores, mode);
          let answer;
          tx.oncomplete = () => ok(answer);
          tx.onabort = () => fail(tx.error ?? new Error("Storage limit reached"));
          run(tx.objectStore(stores[0]), result => { answer = result; }, tx);
        });
      }
      resolve({
        close: () => db.close(),
        subscriptions: run => transaction("readwrite", run, ["subscriptions"]),
        reserve: (claim, today) => transaction("readwrite", (store, done, tx) => {
          const get = store.get(claim.key);
          get.onsuccess = () => {
            if (get.result?.revision !== claim.revision || get.result.run !== claim.run) return;
            const ledger = tx.objectStore("allowances");
            const read = ledger.get(claim.key);
            read.onsuccess = () => {
              if (read.result >= today) return;
              ledger.put(today, claim.key);
              done(true);
            };
            // Only a one-way feed digest and the current UTC day survive revocation.
            const stale = ledger.openCursor();
            stale.onsuccess = () => {
              const cursor = stale.result;
              if (!cursor) return;
              if (cursor.value < today) cursor.delete();
              cursor.continue();
            };
          };
        }, ["subscriptions","allowances"]),
        list: () => transaction("readonly", (store, done) => {
          const query = store.getAll();
          query.onsuccess = () => done(query.result);
        }),
        remove: id => transaction("readwrite", store => store.delete(id)),
        progress: (id, seconds) => transaction("readwrite", store => {
          const query = store.get(id);
          query.onsuccess = () => {
            const row = query.result;
            // A delayed event must never restore a deleted copy.
            if (row && !row.book && Number.isFinite(seconds) && seconds >= 0)
              store.put({...row, seconds});
          };
        }),
        save: (name, blob, book = "", episode = "", claim = null) => transaction("readwrite", (store, done, tx) => {
          const query = store.getAll();
          const add = () => {
            if (episode) {
              const existing = query.result.find(row => row.episode === episode);
              if (existing) return done(existing.id);
            }
            const used = query.result.reduce((sum, row) => sum + row.blob.size, 0);
            if (!name || !blob.size || blob.size > fileLimit || used + blob.size > totalLimit || query.result.length >= 32) {
              store.transaction.abort();
              return;
            }
            const entry = store.add({name, blob, book, ...(episode && {episode})});
            entry.onsuccess = () => done(entry.result);
          };
          query.onsuccess = () => {
            if (!claim) return add();
            // The media write, consent check and episode checkpoint commit together.
            const rules = tx.objectStore("subscriptions");
            const read = rules.get(claim.key);
            read.onsuccess = () => {
              const rule = read.result;
              if (!rule || rule.revision !== claim.revision || rule.run !== claim.run ||
                  rule.lease < Date.now() || !episode || !claim.run) return tx.abort();
              rules.put({...rule, last:episode});
              add();
            };
          };
        }, claim ? ["media","subscriptions"] : ["media"]),
      });
    };
  });
}

export async function publicKey(url) {
  if (!globalThis.crypto?.subtle) return "";
  const data = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(url));
  return Array.from(new Uint8Array(data), b => b.toString(16).padStart(2, "0")).join("");
}

export async function setupOffline({selected, track}, play) {
  const download = document.getElementById("sources-download");
  const get = id => document.getElementById("offline-" + id);
  const list = get("list"), status = get("status");
  const tell = message => { status.textContent = message; };
  let db, items = [], active = null, recording = false, pending = false;
  try {
    db = await openFiles();
    await refresh();
  } catch {
    download.disabled = true;
    return tell("Device downloads unavailable here.");
  }
  get("controls").hidden = false;
  function buttons() {
    get("play").disabled = get("remove").disabled = !items.length;
    get("save").disabled = download.disabled = !!active;
    get("cancel").hidden = !active || recording;
    get("record").disabled = get("minutes").disabled = get("delay").disabled = !!active;
    get("stop").hidden = !recording || pending;
    get("discard").hidden = !recording;
    get("discard").textContent = pending ? "Cancel timer" : "Discard recording";
  }
  async function refresh() {
    const current = list.value;
    items = (await db.list()).filter(row => !row.book);
    list.replaceChildren();
    for (const row of items) list.add(new Option(row.name + " · " + (row.blob.size / 1048576).toFixed(1) + " MiB", row.id));
    if (current && items.some(row => String(row.id) === current)) list.value = current;
    buttons();
  }
  get("play").onclick = () => {
    const item = items[list.selectedIndex];
    if (!item) return;
    play(URL.createObjectURL(item.blob), (video, url) => {
      const events = new AbortController();
      const options = {signal:events.signal};
      let savedAt = Date.now();
      const save = () => {
        if (video.src !== url || !video.readyState || !Number.isFinite(video.duration)) return;
        const seconds = video.ended || video.currentTime >= video.duration - 0.5 ? 0 : video.currentTime;
        if (!Number.isFinite(seconds) || seconds < 0 || item.seconds === seconds) return;
        savedAt = Date.now();
        item.seconds = seconds;
        const row = items.find(row => row.id === item.id);
        if (row) row.seconds = seconds;
        db.progress(item.id, seconds).catch(() => tell("Playback position could not be saved."));
      };
      video.addEventListener("loadedmetadata", () => {
        if (video.src === url && item.seconds > 0 && item.seconds < video.duration) video.currentTime = item.seconds;
      }, options);
      video.addEventListener("timeupdate", () => { if (Date.now()-savedAt > 15000) save(); }, options);
      for (const event of ["pause", "seeked", "ended"]) video.addEventListener(event, save, options);
      window.addEventListener("pagehide", save, options);
      return () => { save(); events.abort(); };
    });
  };
  get("remove").onclick = async () => {
    const item = items[list.selectedIndex];
    if (!item) return;
    try {
      await db.remove(item.id);
      await refresh();
      tell("Removed the offline copy.");
    } catch { tell("Could not remove the copy."); }
  };
  get("stop").onclick = () => { if (recording && !pending) active.abort("save"); };
  get("discard").onclick = () => { if (recording) active.abort("discard"); };
  get("record").onclick = async () => {
    if (active) return;
    const item = selected(), minutes = Number(get("minutes").value);
    if (!item || item.kind !== "media" || !/\.(ts|m3u8)$/i.test(item.url) || ![1,5,15,30].includes(minutes))
      return tell("Save and select a public .ts or .m3u8 stream as Audio or video first.");
    const delay = get("delay").valueAsNumber;
    if (!Number.isInteger(delay) || delay < 0 || delay > 1440)
      return tell("Choose a whole number of minutes from 0 to 1440.");
    const controller = active = new AbortController();
    const discard = () => controller.abort("discard");
    window.addEventListener("pagehide", discard);
    let timer, idle;
    const arm = () => {
      clearTimeout(idle);
      idle = setTimeout(() => controller.abort("timeout"), 20000);
    };
    recording = true;
    pending = true;
    buttons();
    try {
      const remaining = await recordingWindow(delay, minutes, controller.signal, seconds =>
        tell("Recording " + item.name + " in " + seconds + " seconds. Keep this screen open."));
      if (controller.signal.aborted) throw new Error("Cancelled");
      pending = false;
      buttons();
      timer = setTimeout(() => controller.abort("save"), remaining);
      arm();
      tell("Opening " + item.name + "…");
      const stream = await capture(item, controller, size => {
        arm();
        tell("Recording " + item.name + " · " + (size / 1048576).toFixed(1) + " MiB");
      }, remaining);
      clearTimeout(timer);
      clearTimeout(idle);
      get("stop").hidden = get("discard").hidden = true;
      tell("Preparing your recording…");
      const {remux} = await import("./remux.js");
      const blob = await remux(stream);
      if (controller.signal.reason === "discard") throw new Error("Cancelled");
      await db.save(item.name + " · " + new Date().toLocaleString(), blob);
      await refresh();
      list.selectedIndex = items.length - 1;
      tell("Saved this recording for offline playback.");
    } catch {
      tell(controller.signal.reason === "discard" ? (pending ? "Timer cancelled." : "Recording discarded.") :
        pending ? "The recording window has passed." :
        "No recording saved. Check the HTTPS stream, AVC/AAC tracks and device storage.");
    } finally {
      clearTimeout(timer);
      clearTimeout(idle);
      window.removeEventListener("pagehide", discard);
      active = null;
      pending = recording = false;
      buttons();
    }
  };
  get("cancel").onclick = () => active?.abort();
  download.onclick = () => {
    const row = track();
    if (row) saveFile({...row, kind:"media"});
  };
  get("save").onclick = () => saveFile(selected());
  async function saveFile(item) {
    if (!item || item.kind !== "media") return tell("Select a saved audio or video file first.");
    if (active) return;
    const controller = active = new AbortController();
    const timer = setTimeout(() => controller.abort(), 180000);
    buttons();
    tell("Opening " + item.name + "…");
    try {
      const blob = await fetchFile(item, controller.signal, size =>
        tell("Downloading " + item.name + " · " + (size / 1048576).toFixed(1) + " MiB"));
      get("cancel").hidden = true;
      const id = await db.save(item.name, blob, "", await publicKey(item.url));
      await refresh();
      list.value = String(id);
      tell("Saved " + item.name + " for offline playback.");
    } catch {
      tell(controller.signal.aborted ? "Download stopped." :
        "Could not save. Check direct file access, storage and the 64 MiB file limit.");
    } finally {
      clearTimeout(timer);
      active = null;
      buttons();
    }
  }
  return {db, refresh};
}
