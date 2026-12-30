// SPDX-License-Identifier: GPL-3.0-or-later
// Device subscriptions are only for explicitly saved, public RSS and Atom sources.
// Server accounts, temporary links and media session headers are never used.
import { browse, source } from "./sources.js";
import { fetchFile, publicKey } from "./offline.js";

export const podcastTask = "pleazyng-public-podcasts-v1";
const interval = 30 * 60 * 1000;
const day = 86400000;
const active = new Map();
const nonce = () => Array.from(crypto.getRandomValues(new Uint32Array(4))).join(".");
const all = db => db.subscriptions((store, done) => {
  const req = store.getAll();
  req.onsuccess = () => done(req.result);
});
const channel = () => typeof BroadcastChannel === "function" ? new BroadcastChannel(podcastTask) : null;

export function episode(feed, item) {
  if (!item || !/^[1-9]\d{0,7}$/.test(item.length) || Number(item.length) > 64*1024*1024 ||
      !/^audio\//i.test(item.type) || typeof item.url !== "string" ||
      /[\\?#\x00-\x1f]/.test(item.url)) return null;
  try {
    const url = new URL(item.url, feed.url);
    if (url.origin !== new URL(feed.url).origin || !/\.(mp3|m4a|ogg|opus|wav|aac|flac)$/i.test(url.pathname)) return null;
    const row = source({name:item.name || feed.name, url:url.href, kind:"media"});
    return {...row, bytes:Number(item.length)};
  } catch { return null; }
}

function parseLatest(feed, body) {
  if (/<!\s*(doctype|entity)/i.test(body)) return null;
  const xml = new DOMParser().parseFromString(body, "application/xml");
  const atom = xml.documentElement.localName === "feed";
  const first = xml.querySelector(atom ? "feed > entry" : "rss > channel > item");
  const file = first?.querySelector(atom ? ':scope > link[rel="enclosure"]' : ":scope > enclosure");
  if (!file || xml.querySelector("parsererror")) return null;
  return episode(feed, {name:first.querySelector(":scope > title")?.textContent.trim(),
    url:file.getAttribute(atom ? "href" : "url"), type:file.getAttribute("type"), length:file.getAttribute("length")});
}

// Serialize claims and budget reservations across tabs and the service worker.
// A re-enabled subscription is a new grant and cannot complete an old request.
function update(db, key, change) {
  return db.subscriptions((store, done) => {
    const read = store.get(key);
    read.onsuccess = () => {
      const row = change(read.result);
      if (row) store.put(row);
      done(row);
    };
  });
}

export async function checkFeed(db, feed, parse = parseLatest) {
  const key = await publicKey(feed.url);
  if (!key || active.has(key)) return;
  const now = Date.now();
  const claim = await update(db, key, row => {
    if (!row || now < row.next || now < row.lease || (row.url && row.url !== feed.url)) return;
    return {...row, next:now+interval, lease:now+180000, run:nonce()};
  });
  if (!claim) return;
  const controller = new AbortController();
  active.set(key, controller);
  const bus = channel();
  if (bus) bus.onmessage = e => { if (e.data?.stop === key) controller.abort(); };
  const timeout = setTimeout(() => controller.abort(), 175000);
  const current = row => row?.revision === claim.revision && row.run === claim.run;
  try {
    const item = await browse(feed, controller.signal, parse);
    if (!item) return "The latest item needs a same-site audio file with a declared size.";
    const id = await publicKey(item.url);
    if (id === claim.last) return "No new episode.";
    const existing = (await db.list()).find(row => row.episode === id);
    if (existing) {
      await update(db, key, row => current(row) && {...row, last:id});
      return "Episode already saved.";
    }
    const today = Math.floor(Date.now()/day);
    const reserved = await db.reserve(claim, today);
    if (!reserved) return "Daily download limit reached.";
    const blob = await fetchFile(item, controller.signal, () => {}, item.bytes);
    controller.signal.throwIfAborted();
    await db.save(item.name, blob, "", id, claim);
    bus?.postMessage({saved:key});
    return "Saved " + item.name + ".";
  } finally {
    bus?.close();
    clearTimeout(timeout);
    active.delete(key);
    await update(db, key, row => current(row) && {...row, run:"", lease:0});
  }
}

export async function backgroundCheck(db, scope, parse) {
  for (const row of await all(db)) {
    if (row.scope !== scope || !row.url || row.url.includes("?")) continue;
    try {
      const feed = source({name:"Podcast", kind:"feed", url:row.url});
      if (row.key === await publicKey(feed.url)) await checkFeed(db, feed, parse);
    } catch { /* One unreachable show must not block the next. */ }
  }
}

export function setupPodcasts(sources, {db, refresh}, browser) {
  const root = document.getElementById("podcast-controls");
  const box = document.getElementById("podcast-follow");
  const status = document.getElementById("podcast-status");
  const controls = document.getElementById("sources-controls");
  const bus = channel();
  const scope = browser ? new URL("./", location.href).href : "";
  const message = (feed, value) => { if (feed === sources.selected()) status.textContent = value; };
  const consent = document.getElementById("podcast-terms");
  consent.textContent = "Checks every 30 minutes while open. One same-site audio download attempt per show per UTC day, up to 64 MiB. Uses your current connection. Unchecking keeps saved files." +
    (browser ? " This site stores the public feed address and can also check when closed if the browser allows periodic updates." : "");
  let generation = 0;
  async function select(feed) {
    const id = ++generation;
    root.hidden = true;
    if (feed?.kind !== "feed" || !globalThis.crypto?.subtle) return;
    try {
      const key = await publicKey(feed.url);
      const rows = await all(db);
      if (generation !== id) return;
      box.checked = rows.some(row => row.key === key);
      root.hidden = false;
      status.textContent = "";
    } catch { /* Ordinary manual playback still works. */ }
  }
  async function schedule() {
    if (!browser || !navigator.serviceWorker) return;
    const registration = await navigator.serviceWorker.getRegistration();
    if (!registration?.periodicSync || registration.scope !== scope) return;
    if ((await all(db)).some(r => r.scope === scope))
      await registration.periodicSync.register(podcastTask, {minInterval:day});
    else await registration.periodicSync.unregister(podcastTask);
  }
  async function remove(feed) {
    const key = await publicKey(feed.url);
    active.get(key)?.abort();
    await db.subscriptions(store => store.delete(key));
    bus?.postMessage({stop:key});
    schedule().catch(() => {});
  }
  async function run(feed) {
    try {
      const result = await checkFeed(db, feed);
      if (result) {
        await refresh();
        if (box.checked) message(feed, result);
      }
    } catch { if (box.checked) message(feed, "Could not update. Check the connection and available storage."); }
  }
  async function poll() {
    if (document.hidden || !navigator.onLine) return;
    for (const feed of sources.feeds()) {
      if (document.hidden) return;
      await run(feed);
    }
  }
  if (bus) bus.onmessage = e => {
    if (e.data?.saved) refresh().catch(() => {});
    if (e.data?.stop) select(sources.selected());
  };
  box.onchange = async () => {
    const feed = sources.selected();
    if (feed?.kind !== "feed") return;
    controls.disabled = true;
    try {
      if (box.checked) {
        const key = await publicKey(feed.url);
        await db.subscriptions((store, done) => {
          const query = store.count();
          query.onsuccess = () => {
            if (query.result >= 5) return store.transaction.abort();
            store.add({key, revision:nonce(), next:0, lease:0, ...(browser && {url:feed.url, scope})});
            done(true);
          };
        });
        message(feed, "Checking the latest episode…");
        schedule().catch(() => {});
        run(feed);
      } else {
        await remove(feed);
        message(feed, "Automatic updates off. Saved files kept.");
      }
    } catch {
      await select(feed);
      message(feed, "Could not change updates. You can follow up to five feeds.");
    } finally { controls.disabled = false; }
  };
  sources.watchFeeds(select, remove);
  if (!globalThis.crypto?.subtle) return;
  schedule().catch(() => {});
  setInterval(poll, interval);
  window.addEventListener("online", poll);
  document.addEventListener("visibilitychange", () => { if (!document.hidden) poll(); });
  poll();
}
