// SPDX-License-Identifier: GPL-3.0-or-later
import { gameInvite } from "../gameInvite.ts";

const limit = 48;
const storageKey = "pleazyng.games.v1";
const identity = row => row.protocol + ":" + row.name.toLowerCase();

function title(value) {
  if (typeof value !== "string" || !value.trim() || value.length > 48 ||
      /[\x00-\x1f\x7f]|:\/\/|[#?&=]|[A-Za-z0-9_-]{43}/.test(value)) throw Error("Invalid game name");
  return value.trim();
}

export function readGames(body) {
  if (body == null) return [];
  if (typeof body !== "string" || body.length > 16000) throw Error("Invalid games");
  const rows = JSON.parse(body);
  if (!Array.isArray(rows) || rows.length > limit) throw Error("Invalid games");
  const seen = new Set();
  return rows.map(row => {
    if (!row || !["steam", "moonlight"].includes(row.protocol) ||
        typeof row.favorite !== "boolean" || Object.keys(row).length !== 3) throw Error("Invalid game");
    const game = {name:title(row.name), protocol:row.protocol, favorite:row.favorite};
    if (seen.has(identity(game))) throw Error("Duplicate game");
    seen.add(identity(game));
    return game;
  });
}

export function rememberGame(rows, protocol, name) {
  const row = {protocol, name:title(name), favorite:false};
  const old = rows.find(game => identity(game) === identity(row));
  if (old) row.favorite = old.favorite;
  if (!old && rows.length >= limit) throw Error("Library full");
  return [row, ...rows.filter(game => game !== old)];
}

// Only the label, service, favorite and list order survive a restart.
// The native Vega host owns the live invitations while the home view unmounts.
export async function setupGames(browser, bridge) {
  const get = id => document.getElementById("game" + (id ? "-" + id : ""));
  const form = get(""), name = get("name"), provider = get("provider"), link = get("link");
  const list = get("list"), notice = get("status"), search = get("search"), filter = get("filter");
  const sessions = new Map();
  let rows = [], busy = false, writable = false;
  const store = async () => {
    const value = JSON.stringify(rows);
    if (browser) localStorage.setItem(storageKey, value);
    else await bridge("gameStore", {op:"set", value});
  };
  function button(label, click) {
    const element = document.createElement("button");
    element.type = "button";
    element.textContent = label;
    element.onclick = click;
    return element;
  }
  function launch(row, invite) {
    const key = row ? identity(row) : undefined;
    if (browser) {
      if (key) sessions.set(key, invite);
      window.open(invite.url, "_blank", "noopener,noreferrer");
      notice.textContent = "Allow pop-ups for this site if the game did not open.";
    } else {
      if (key) sessions.set(key, true);
      globalThis.ReactNativeWebView.postMessage(JSON.stringify({
        type:"gameInvite", protocol:row?.protocol || provider.value, url:invite?.url, key,
      }));
    }
  }
  async function update(next, then) {
    if (busy || !writable) return;
    busy = true;
    const previous = rows;
    rows = next;
    try {
      await store();
      notice.textContent = "";
    } catch {
      rows = previous;
      notice.textContent = "Game library could not be saved. Try opening without a name.";
      return;
    } finally {
      busy = false;
      render();
    }
    then?.();
  }
  function render() {
    list.replaceChildren();
    const query = search.value.trim().toLowerCase();
    for (const row of rows) {
      if (!row.name.toLowerCase().includes(query) || (filter.value === "favorites" && !row.favorite)) continue;
      const key = identity(row);
      const line = document.createElement("div");
      line.className = "actions";
      const label = document.createElement("span");
      label.textContent = row.name + " · " + (row.protocol === "steam" ? "Steam" : "Moonlight");
      function reconnect() {
        name.value = row.name;
        provider.value = row.protocol;
        link.value = "";
        link.focus();
        notice.textContent = "Enter a fresh invitation for " + row.name + ".";
      }
      if (sessions.has(key)) line.append(button("Play", () => {
        const active = sessions.get(key);
        if (!active) return reconnect();
        update(rememberGame(rows, row.protocol, row.name), () => launch(row, browser ? active : null));
      }));
      line.prepend(label);
      line.append(button(sessions.has(key) ? "Change invitation" : "Connect", reconnect),
        button(row.favorite ? "Unfavorite" : "Favorite", () =>
          update(rows.map(item => item === row ? {...row, favorite:!row.favorite} : item))),
        button("Remove", () => update(rows.filter(item => item !== row), () => {
          sessions.delete(key);
          if (identity({name:name.value.trim(), protocol:provider.value}) === key) link.value = name.value = "";
          if (!browser) globalThis.ReactNativeWebView.postMessage(JSON.stringify({type:"forgetGame", key}));
        })));
      list.append(line);
    }
    if (!list.childElementCount) list.textContent = rows.length ? "No matching games." : "No games saved.";
  }
  search.oninput = filter.onchange = render;
  form.onsubmit = event => {
    event.preventDefault();
    if (busy) return;
    const protocol = provider.value;
    const invite = gameInvite(JSON.stringify({type:"gameInvite", protocol, url:link.value}));
    if (!invite) { notice.textContent = "Check the invitation and game service."; return; }
    if (!browser && !globalThis.ReactNativeWebView) { notice.textContent = "Open this screen on Vega."; return; }
    if (!name.value.trim()) {
      link.value = "";
      launch(null, invite);
      return;
    }
    if (!writable) { notice.textContent = "Game library unavailable. Leave the name blank to play once."; return; }
    try {
      const next = rememberGame(rows, protocol, name.value);
      update(next, () => {
        link.value = name.value = "";
        search.value = "";
        filter.value = "recent";
        launch(next[0], invite);
        render();
      });
    } catch {
      notice.textContent = "Use a short game name without links or keys. The library holds 48 games.";
    }
  };
  try {
    rows = readGames(browser ? localStorage.getItem(storageKey) : await bridge("gameStore", {op:"get"}));
    if (!browser) {
      const keys = await bridge("gameStore", {op:"sessions"});
      for (const row of rows) if (keys.includes(identity(row))) sessions.set(identity(row), true);
    }
    writable = true;
  } catch {
    notice.textContent = "Saved games unavailable. Leave the name blank to play once.";
  }
  render();
}
