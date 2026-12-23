// Keep credentials in this WebView session. Never display authenticated URLs.
export const demoServer = "https://demo.jellyfin.org/stable";
const pageSize = 40;

export async function connect(provider, address, username, password, privateProxy = "") {
  const url = new URL(address.trim());
  if (url.protocol !== "https:" || url.username || url.password || /[?#]/.test(url.href))
    throw new Error("Invalid server");
  let base = url.href.replace(/\/+$/, "");
  if (privateProxy) {
    const route = new URL(privateProxy);
    if (route.protocol !== "http:" || route.hostname !== "127.0.0.1" ||
        route.username || route.password || route.search || route.hash ||
        !/^\/[A-Za-z0-9_-]{20,80}\/$/.test(route.pathname))
      throw new Error("Invalid private route");
    // Every API and media request uses this loopback capability. There is no
    // direct-network fallback if the native tunnel stops or rejects a request.
    base = route.href.replace(/\/$/, "");
  }
  const plex = provider === "Plex";
  const device = Array.from(crypto.getRandomValues(new Uint8Array(16)), b => b.toString(16).padStart(2, "0")).join("");
  const headers = { Accept: "application/json" };
  const options = { headers, redirect: "error", credentials: "omit", cache: "no-store" };
  async function request(path, method = "GET", body) {
    const response = await fetch(base + path, {
      ...options, method, body, signal: AbortSignal.timeout(15000),
    });
    if (!response.ok) throw new Error("Server request failed");
    return response;
  }

  let token, user;
  if (plex) {
    token = password.trim();
    if (!token) throw new Error("Missing Plex token");
    headers["X-Plex-Token"] = token;
    headers["X-Plex-Client-Identifier"] = device;
    headers["X-Plex-Product"] = "Pleazyng";
  } else {
    if (!["Jellyfin", "Emby"].includes(provider) || !username.trim()) throw new Error("Invalid account");
    const auth = provider === "Emby" ? "X-Emby-Authorization" : "Authorization";
    headers[auth] = 'MediaBrowser Client="Pleazyng", Device="Vega", DeviceId="' + device + '", Version="3.0.61"';
    headers["Content-Type"] = "application/json";
    const res = await request("/Users/AuthenticateByName", "POST", JSON.stringify({Username: username.trim(), Pw: password}));
    const data = await res.json();
    token = data.AccessToken;
    user = data.User?.Id;
    if (!/^[\w-]+$/.test(user || "") || !/^[\w.-]+$/.test(token || "")) throw new Error("Invalid session");
    headers[auth] += ', Token="' + token + '"';
    if (provider === "Emby") headers["X-Emby-Token"] = token;
  }

  async function videos(start = 0) {
    const items = [];
    if (plex) {
      const res = await request("/library/all?type=1,4&X-Plex-Container-Start=" + start + "&X-Plex-Container-Size=" + pageSize);
      const {Metadata = [], totalSize} = (await res.json()).MediaContainer;
      for (const item of Metadata) {
        const part = item.Media?.[0]?.Part?.[0]?.key;
        if (/^\/library\/parts\/\d+\/\d+\/[^/?#\\]+$/.test(part))
          items.push({title: item.title, path: part + "?X-Plex-Token="});
      }
      return {items, more: totalSize == null ? Metadata.length === pageSize : start + pageSize < totalSize};
    }
    const path = provider === "Emby" ? "/Users/" + user + "/Items?" : "/Items?UserId=" + user + "&";
    const res = await request(path + "Recursive=true&IncludeItemTypes=Movie,Episode,Video&SortBy=SortName&StartIndex=" + start + "&Limit=" + pageSize);
    const {Items, TotalRecordCount} = await res.json();
    for (const item of Items) {
      if (!/^[\w-]+$/.test(item.Id || "")) continue;
      items.push({title: [item.SeriesName, item.Name].filter(Boolean).join(" · "),
        path: "/Videos/" + item.Id + "/stream?Static=true&api_key="});
    }
    return {items, more: start + pageSize < TotalRecordCount};
  }
  return {
    videos,
    // HTML video cannot set custom headers. Bind playback to the selected server.
    stream(item) {
      if (!token || !/^\/(Videos|library\/parts)\//.test(item.path)) throw new Error("Invalid video");
      return base + item.path + encodeURIComponent(token);
    },
    async logout() {
      token = "";
      if (!plex) await request("/Sessions/Logout", "POST").catch(() => {});
    },
  };
}

export function setupLibrary(play, clear, privateRequest) {
  const byId = id => document.getElementById(id);
  const providers = byId("providers"), login = byId("login"), library = byId("library");
  const address = byId("server"), user = byId("username"), secret = byId("password");
  const privateConfig = byId("private-config");
  const privateProvider = byId("private-provider"), privateControl = byId("private-control");
  const privateQr = byId("private-qr"), privateAuth = byId("private-auth");
  const demo = byId("demo"), message = byId("message"), list = byId("videos");
  const previous = byId("previous"), next = byId("next"), submit = byId("signin");
  let provider, session, page, privateToken, privateProxy = "", privateRouteKey = "", privateRouteConfig = "", start = 0;
  function busy(value) {
    for (const control of [...login.elements, previous, next, byId("logout")]) control.disabled = value;
  }
  function reset() {
    if (session) clear();
    if (privateToken) privateRequest({op:"stop",token:privateToken}).catch(() => {});
    privateToken = undefined;
    privateProxy = "";
    privateRouteKey = "";
    privateRouteConfig = "";
    session?.logout();
    session = page = undefined;
    list.replaceChildren();
    login.reset();
    privateAuth.hidden = true;
    login.hidden = library.hidden = true;
    providers.hidden = false;
    message.textContent = "";
    providers.querySelector("button").focus();
  }
  privateProvider.onchange = () => {
    const wg = privateProvider.value === "WireGuard";
    const tail = privateProvider.value === "Tailscale or Headscale";
    const cat = privateProvider.value === "Tailcat";
    byId("private-config-label").textContent = wg ? "WireGuard client config" : cat ? "Tailcat listener address" : "No config needed";
    privateConfig.hidden = !wg && !cat;
    privateQr.parentElement.hidden = !wg;
    byId("private-control-row").hidden = !tail;
    privateConfig.placeholder = wg ? "[Interface]\nPrivateKey = …\nAddress = …\nDNS = …\n\n[Peer]\nPublicKey = …\nEndpoint = …\nAllowedIPs = …" : "Enter the listener address supplied by the server owner.";
  };
  privateQr.onchange = async () => {
    const file = privateQr.files?.[0];
    if (!file) return;
    if (file.size > 11 * 1024 * 1024) { message.textContent = "Choose a QR image smaller than 11 MB."; privateQr.value = ""; return; }
    try {
      const data = await new Promise((resolve, reject) => {
        const reader = new FileReader();
        reader.onload = () => resolve(String(reader.result).split(",")[1] || "");
        reader.onerror = reject;
        reader.readAsDataURL(file);
      });
      const result = JSON.parse(await privateRequest({op:"qr",image:data}));
      if (typeof result.config !== "string") throw new Error("This QR is not a WireGuard client configuration.");
      privateConfig.value = result.config;
      privateProvider.value = "WireGuard";
      privateProvider.onchange();
      message.textContent = "WireGuard QR imported. Check the server address, then sign in.";
    } catch (error) {
      message.textContent = error instanceof Error ? error.message : "Could not read that QR image.";
    } finally {
      privateQr.value = "";
    }
  };
  for (const button of providers.querySelectorAll("button[data-provider]")) {
    button.onclick = () => {
      provider = button.dataset.provider;
      providers.hidden = true;
      login.hidden = false;
      byId("service").textContent = provider;
      byId("user-row").hidden = user.disabled = provider === "Plex";
      user.required = provider !== "Plex";
      secret.required = provider === "Plex";
      byId("secret-label").textContent = secret.required ? "Plex access token" : "Password (optional)";
      demo.hidden = provider !== "Jellyfin";
      (demo.hidden ? address : demo).focus();
    };
  }
  demo.onclick = () => {
    address.value = demoServer;
    user.value = "demo";
    secret.value = "";
    message.textContent = "Public Jellyfin demo · No password required.";
    submit.focus();
  };
  async function showVideos(offset) {
    busy(true);
    message.textContent = "Loading videos…";
    try {
      const result = await session.videos(offset);
      page = result;
      start = offset;
      list.replaceChildren(...page.items.map((item, index) => new Option(item.title, String(index))));
      login.hidden = true;
      library.hidden = false;
      previous.hidden = start === 0;
      next.hidden = !page.more;
      byId("watch").disabled = list.disabled = !page.items.length;
      message.textContent = page.items.length ? "" : "No videos found on this page.";
    } catch {
      message.textContent = "Could not load videos. Check the server and library access.";
      if (!page) {
        session.logout();
        session = undefined;
      }
    } finally {
      busy(false);
      (login.hidden ? (list.disabled ? byId("logout") : byId("watch")) : address).focus();
    }
  }
  login.onsubmit = async event => {
    event.preventDefault();
    if (submit.disabled || login.hidden) return;
    busy(true);
    message.textContent = "Signing in…";
    try {
      let route = "";
      if (privateProvider.value !== "" && (privateConfig.value.trim() || privateProvider.value !== "WireGuard")) {
        const server = new URL(address.value.trim());
        if (server.protocol !== "https:" || server.username || server.password || server.search || server.hash)
          throw new Error("Private media servers must use an HTTPS origin.");
        const port = server.port || "443";
        const routeKey = [server.hostname, port, privateProvider.value, privateControl.value.trim()].join("|");
        if (privateToken) {
          if (routeKey !== privateRouteKey || privateConfig.value.trim() !== privateRouteConfig)
            throw new Error("Cancel this sign-in before changing the private server or provider.");
          const status = JSON.parse(await privateRequest({op:"status",token:privateToken}));
          if (status.ready !== true) {
            if (typeof status.url === "string" && /^https:\/\//i.test(status.url)) showTailnetApproval(status.url);
            busy(false);
            message.textContent = "Approve this device, then choose Sign in again.";
            return;
          }
          route = privateProxy;
        } else {
          const isTail = privateProvider.value === "Tailscale or Headscale";
          const config = privateProvider.value === "Tailcat" ? privateConfig.value.trim() : privateConfig.value;
          if (privateProvider.value === "Tailcat" && !config.startsWith("tc")) throw new Error("Enter the Tailcat listener address from your server owner.");
          if (isTail && privateControl.value && !/^https:\/\//i.test(privateControl.value.trim())) throw new Error("Headscale control URLs must use HTTPS.");
          const result = JSON.parse(await privateRequest({
            op:"start", provider:privateProvider.value === "Tailcat" ? "Tailcat" : isTail ? "Tailscale" : "WireGuard",
            control:privateControl.value.trim(), host:server.hostname, port, scheme:"https", config, proxy:true,
          }));
          if (result.error || typeof result.proxy !== "string" || typeof result.token !== "string")
            throw new Error("Private connection could not start.");
          route = privateProxy = result.proxy;
          privateToken = result.token;
          privateRouteKey = routeKey;
          privateRouteConfig = config.trim();
          if (typeof result.authUrl === "string" && /^https:\/\//i.test(result.authUrl) && result.ready !== true) {
            showTailnetApproval(result.authUrl);
            busy(false);
            message.textContent = "Approve this device, then choose Sign in again.";
            return;
          }
          privateAuth.hidden = true;
        }
        if (privateProvider.value === "Tailscale or Headscale") {
          message.textContent = "Tailscale connection ready.";
        }
      }
      session = await connect(provider, address.value, user.value, secret.value, route);
      privateConfig.value = "";
      privateRouteConfig = "";
      await showVideos(0);
    } catch {
      if (privateToken) privateRequest({op:"stop",token:privateToken}).catch(() => {});
      privateToken = undefined;
      privateProxy = privateRouteKey = "";
      privateRouteConfig = "";
      busy(false);
      message.textContent = "Sign-in failed. Check the HTTPS server address and credentials.";
      address.focus();
    } finally {
      secret.value = "";
    }
  };
  function showTailnetApproval(url) {
    privateAuth.hidden = false;
    privateAuth.onclick = event => { event.preventDefault(); privateRequest({op:"openExternal",url}); };
  }
  previous.onclick = () => showVideos(start - pageSize);
  next.onclick = () => showVideos(start + pageSize);
  byId("cancel").onclick = byId("logout").onclick = reset;
  byId("watch").onclick = () => {
    play(session.stream(page.items[list.selectedIndex]));
    byId("toggle").focus();
  };
}
