// SPDX-License-Identifier: GPL-3.0-or-later
// The build inserts a revision of the player and markup. Only the static
// app shell is cached here. Public feed downloads use the offline store.
import { workerEpisode } from "../vega/web/feed-worker.js";
import { openFiles } from "../vega/web/offline.js";
import { backgroundCheck, podcastTask } from "../vega/web/podcasts.js";

self.addEventListener("periodicsync", event => {
  if (event.tag !== podcastTask) return;
  event.waitUntil(openFiles().then(async db => {
    try { await backgroundCheck(db, self.registration.scope, workerEpisode); }
    finally { db.close(); }
  }));
});

const prefix = "pleazyng-web-" + self.registration.scope + "-";
const version = prefix + "__PLAYER_REVISION__";
const home = new URL("./", self.location.href).href;
const assets = ["index.html", "bundle.js"].map(path => new URL(path, home).href);
self.addEventListener("install", event => {
  event.waitUntil(caches.open(version).then(cache =>
    cache.addAll(assets.map(url => new Request(url, {cache:"reload", credentials:"omit"})))));
});
self.addEventListener("activate", event => {
  event.waitUntil(caches.keys().then(keys => Promise.all(keys
    .filter(key => key.startsWith(prefix) && key !== version)
    .map(key => caches.delete(key)))).then(() => self.clients.claim()));
});
self.addEventListener("fetch", event => {
  if (event.request.method !== "GET") return;
  const url = event.request.url === home ? assets[0] : event.request.url;
  if (!assets.includes(url)) return;
  event.respondWith(caches.open(version).then(async cache => (await cache.match(url)) ?? fetch(event.request)));
});
