// SPDX-License-Identifier: GPL-3.0-or-later
// Public sources have their own store and never inherit server headers, tokens
// or private route settings. Fetched entries live only in this WebView.
const kinds = new Set(["media", "playlist", "feed"]);
const maxBytes = 2 * 1024 * 1024;
const maxEntries = 500;

function address(value, base) {
  if (typeof value !== "string" || !value.trim() || value.length > 2048 ||
      /[\x00-\x1f\\#]/.test(value)) return null;
  try {
    const url = new URL(value, base);
    return url.protocol === "https:" && !url.username && !url.password && url.href.length <= 2048 ? url.href : null;
  } catch {
    return null;
  }
}
function label(value) {
  if (typeof value !== "string" || /https?:\/\/|[\x00-\x1f]/i.test(value)) return "";
  return value.trim().slice(0, 100);
}

export function source(value) {
  const url = address(value?.url);
  const name = label(value?.name);
  if (!url || !name || !kinds.has(value.kind)) throw new Error("Invalid source");
  return {kind:value.kind, url, name, favorite:value.favorite === true};
}

export function decodeSources(body) {
  if (body == null) return [];
  if (typeof body !== "string" || body.length > 48000) throw new Error("Invalid library");
  const rows = JSON.parse(body);
  if (!Array.isArray(rows) || rows.length > 50) throw new Error("Invalid library");
  const result = rows.map(source);
  if (result.some(item => item.url.includes("?")) ||
      new Set(result.map(item => item.url)).size !== result.length) throw new Error("Invalid saved source");
  return result;
}

export function parseItems(item, body, parser) {
  const rows = [], seen = new Set();
  function add(value, name) {
    const url = address(value, item.url);
    if (url && !seen.has(url)) {
      seen.add(url);
      rows.push({url, name:label(name) || "Track " + (rows.length + 1)});
    }
  }
  if (item.kind === "playlist") {
    // HLS variants, keys and segments belong to the player.
    if (/^\s*#EXT-X-/im.test(body)) return [item];
    let name = "";
    for (const raw of body.split(/\r?\n/)) {
      const line = raw.trim();
      if (line.startsWith("#EXTINF:")) {
        const comma = line.indexOf(",");
        name = comma < 0 ? "" : line.slice(comma + 1);
      } else if (line && !line.startsWith("#")) {
        add(line, name);
        name = "";
        if (rows.length >= maxEntries) break;
      }
    }
  } else if (item.kind === "feed" && !/<!\s*(?:doctype|entity)/i.test(body)) {
    const xml = (parser ?? new DOMParser()).parseFromString(body, "application/xml");
    if (xml.querySelector("parsererror")) return [];
    const atom = xml.documentElement.localName === "feed";
    for (const entry of xml.querySelectorAll(atom ? "feed > entry" : "rss > channel > item")) {
      const links = entry.querySelectorAll(atom ? ':scope > link[rel="enclosure"][href]' : ":scope > enclosure[url]");
      for (const enclosure of links) {
        const type = enclosure.getAttribute("type");
        if (type && !/^(audio|video)\//i.test(type)) continue;
        const count = rows.length;
        add(enclosure.getAttribute(atom ? "href" : "url"), entry.querySelector(":scope > title")?.textContent);
        if (rows.length !== count) break;
      }
      if (rows.length >= maxEntries) break;
    }
  }
  return rows;
}

export async function browse(item, signal, parse = parseItems) {
  item = source(item);
  if (item.kind === "media") return [item];
  const response = await fetch(item.url, {
    redirect:"error", credentials:"omit", cache:"no-store", referrerPolicy:"no-referrer", signal,
  });
  const reader = response.body?.getReader();
  if (!reader) throw new Error("No response");
  const decoder = new TextDecoder();
  let size = 0, body = "";
  try {
    if (!response.ok || Number(response.headers.get("content-length")) > maxBytes) throw new Error("Unavailable");
    for (;;) {
      const {value, done} = await reader.read();
      if (done) break;
      size += value.byteLength;
      if (size > maxBytes) throw new Error("Too large");
      body += decoder.decode(value, {stream:true});
    }
  } finally {
    await reader.cancel().catch(() => {});
  }
  return parse(item, body + decoder.decode());
}

export async function setupSources(play, storage) {
  const get = id => document.getElementById("sources-" + id);
  const form = get("form"), list = get("list"), info = get("message"), tracks = get("tracks");
  const search = get("search"), favorites = get("favorites");
  const tell = message => { info.textContent = message; };
  let rows = [], items = [], active, writable = false;
  let followSelection, beforeRemove;
  const selected = () => list.selectedIndex < 0 ? undefined : rows[Number(list.value)];
  const filter = get("filter");
  const track = () => tracks.selectedIndex < 0 ? undefined : items[Number(tracks.value)];
  function choices() {
    const query = filter.value.trim().toLowerCase();
    tracks.replaceChildren();
    items.forEach((row, i) => {
      if (row.name.toLowerCase().includes(query)) tracks.add(new Option(row.name, String(i)));
    });
    tracks.disabled = get("play").disabled = get("queue").disabled = !tracks.length;
    get("download").hidden = !track();
  }
  filter.oninput = choices;
  function reset() {
    active?.abort();
    active = null;
    items = [];
    tracks.replaceChildren();
    get("results").hidden = true;
  }
  function select() {
    const item = selected();
    followSelection?.(item);
    get("favorite").textContent = item?.favorite ? "Unfavorite" : "Favorite";
    for (const id of ["favorite", "remove", "open"]) get(id).disabled = !item;
  }
  function render(preferred) {
    list.replaceChildren();
    const query = search.value.trim().toLowerCase();
    rows.forEach((row, i) => {
      if ((favorites.checked && !row.favorite) || !row.name.toLowerCase().includes(query)) return;
      const option = new Option((row.favorite ? "★ " : "") + row.name, String(i));
      list.add(option);
      if (row.url === preferred) list.value = String(i);
    });
    list.disabled = !list.length;
    select();
  }
  async function change(next, preferred) {
    get("controls").disabled = true;
    try {
      const body = JSON.stringify(next);
      if (!writable || next.length > 50 || new TextEncoder().encode(body).length > 48000)
        throw new Error("Storage unavailable");
      for (const old of rows) {
        if (old.kind === "feed" && !next.some(row => row.kind === "feed" && row.url === old.url))
          await beforeRemove?.(old);
      }
      await storage({op:"set", value:body});
      rows = next;
      search.value = "";
      favorites.checked = false;
      render(preferred);
      tell("Library updated.");
      return true;
    } catch {
      tell("Could not update saved sources. Check device storage or remove a source.");
      return false;
    } finally {
      get("controls").disabled = false;
    }
  }
  async function open(item) {
    reset();
    if (!item) return;
    if (item.kind === "media") {
      tell(item.name);
      play(item.url);
      return;
    }
    const controller = active = new AbortController();
    const timer = setTimeout(() => controller.abort(), 15000);
    tell("Opening " + item.name + "…");
    try {
      const entries = await browse(item, controller.signal);
      if (active !== controller) return;
      items = entries;
      if (!items.length) return tell("No HTTPS tracks found.");
      filter.value = "";
      choices();
      get("results").hidden = false;
      tracks.focus();
      tell(item.name + " · " + items.length + (items.length === maxEntries ? " (limit reached)" : ""));
    } catch {
      if (active === controller) tell("Cannot open this source. Use a public HTTPS feed or playlist that allows direct requests.");
    } finally {
      clearTimeout(timer);
    }
  }
  form.onsubmit = async event => {
    event.preventDefault();
    let item;
    try { item = source({kind:get("kind").value, url:get("url").value, name:get("name").value}); }
    catch { return tell("Enter a name and a valid HTTPS address without login details."); }
    reset();
    if (event.submitter === get("save")) {
      if (item.url.includes("?")) return tell("Use Open once for addresses with query parameters.");
      const next = rows.slice();
      const index = rows.findIndex(row => row.url === item.url);
      if (index < 0) next.push(item);
      else next[index] = {...item, favorite:rows[index].favorite};
      if (!await change(next, item.url)) return;
    } else open(item);
    get("url").value = get("name").value = "";
  };
  list.onchange = () => { reset(); select(); };
  search.oninput = favorites.onchange = () => { reset(); render(); };
  get("open").onclick = () => open(selected());
  get("favorite").onclick = () => {
    const item = selected();
    if (item) change(rows.map(row => row === item ? {...item, favorite:!item.favorite} : row), item.url);
  };
  get("remove").onclick = () => {
    reset();
    change(rows.filter(row => row !== selected()));
  };
  get("play").onclick = () => {
    const row = track();
    if (row) { tell(row.name); play(row.url); }
  };
  get("queue").onclick = () => {
    if (!track()) return;
    const owner = active;
    const queue = Array.from(tracks.options).slice(tracks.selectedIndex).map(option => items[Number(option.value)]);
    function advance() {
      if (active !== owner || !queue.length) return;
      const row = queue.shift();
      tell(row.name + " · " + queue.length + " remaining");
      play(row.url, advance);
    }
    advance();
  };
  try {
    rows = decodeSources(await storage({op:"get"}));
    writable = true;
  } catch {
    tell("Saved sources unavailable. Open once is still available.");
  }
  render();
  get("save").disabled = !writable;
  get("controls").disabled = false;
  return {selected, track, feeds:() => rows.filter(row => row.kind === "feed"),
    watchFeeds(choose, remove) {
      followSelection = choose;
      beforeRemove = remove;
      select();
    }};

}
