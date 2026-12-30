// SPDX-License-Identifier: GPL-3.0-or-later
// Open Watch Party v1. Bind exactly one user-selected video to a room.
// Never send file names, server URLs, session tokens or provider metadata.
const maxMs = 604800000;
const natural = n => Number.isSafeInteger(n) && n >= 0;
const identifier = s => typeof s === "string" && /^[\w-]{1,16}$/.test(s);
const check = ok => { if (!ok) throw new Error("Invalid room"); };
const valid = (s, n) => s && s.length <= n && !/[\x00-\x1f\x7f-\x9f\u061c\u200e\u200f\u202a-\u202e\u2066-\u2069]|:\/\//.test(s);

export function relay(code, region) {
  if (code) {
    check(/^[23456789ABCDEFGHJKMNPQRSTUVWXYZ]{6}$/.test(code));
    region = "2345678".includes(code[0]) ? "na" : "9ABCDEF".includes(code[0]) ? "eu" :
      "GHJKMNP".includes(code[0]) ? "asia" : "";
  }
  check(["na","eu","asia"].includes(region));
  return "wss://" + region + ".relay.openwatch.party/v1/ws";
}

export function snapshot(event, previous, code, title, duration) {
  const joining = event.type === "joined";
  const room = joining ? event.room : event;
  check(joining === !previous && natural(room.rev) && room.rev > 0 && natural(room.epoch));
  if (previous && (room.rev <= previous.rev || room.epoch < previous.epoch)) return previous;
  relay(room.code, "");
  check((!code || room.code === code) && (!previous || previous.code === room.code));
  const peer = joining ? event.you.peerId : previous.peer;
  check(identifier(peer) && (!joining || event.code === room.code));
  const peers = room.participants;
  check(Array.isArray(peers) && peers.length > 0 && peers.every(p =>
    identifier(p.peerId) && typeof p.host === "boolean" && typeof p.connected === "boolean"));
  const me = peers.find(p => p.peerId === peer);
  check(me?.connected && peers.filter(p => p.host).length === 1 &&
    new Set(peers.map(p => p.peerId)).size === peers.length);
  const {epoch, rev, phase, positionMs, atMs, rate} = room;
  check(["idle","playing","paused","waiting"].includes(phase) && natural(positionMs) &&
    natural(atMs) && Number.isFinite(rate) && rate >= .5 && rate <= 2);
  let length = previous?.length ?? 0;
  if (previous?.epoch !== epoch) {
    const media = event.media;
    if (media === null) length = 0;
    else {
      length = media.durationMs;
      check(["movie","episode","video"].includes(media.kind) && natural(length) && length > 0 &&
        length <= maxMs && Math.abs(duration - length) <= 1500 && media.title === title);
    }
  }
  check((phase === "idle") === !length && positionMs <= length);
  return {code:room.code, peer, epoch, rev, length, host:me.host, phase, positionMs,
    atMs, rate, count:peers.filter(p => p.connected).length};
}

export function target(room, now) {
  const playing = room.phase === "playing" && now >= room.atMs;
  const position = room.positionMs + (playing ? (now - room.atMs) * room.rate : 0);
  return {playing, position:Math.min(room.length, Math.round(position))};
}

export function setupRoom(video) {
  const get = key => document.getElementById("room-" + key);
  const tell = message => { get("status").textContent = message; };
  let current;
  function leave(message = "Left the room.") {
    if (!current) return;
    const {socket, timer, rate} = current;
    current = null;
    clearInterval(timer);
    if (socket.readyState === 1) socket.send('{"type":"leave"}');
    socket.close();
    video.playbackRate = rate;
    get("leave").hidden = true;
    get("fields").disabled = false;
    tell(message);
  }
  get("leave").onclick = () => leave();
  video.addEventListener("emptied", () => leave());
  video.addEventListener("error", () => leave());
  video.addEventListener("ended", () => leave());
  window.addEventListener("pagehide", () => leave());

  get("form").onsubmit = event => {
    event.preventDefault();
    if (current) return;
    const title = get("title").value.trim(), name = get("name").value.trim();
    const code = get("code").value.replace(/[-\s]/g,"").toUpperCase();
    const duration = Math.round(video.duration * 1000);
    if (!natural(duration) || !duration || duration > maxMs || !video.seekable.length || video.ended)
      return tell("Start a seekable video before opening a room.");
    if (!valid(name,32) || !valid(title,512)) return tell("Enter a display name and a shared title without links.");
    let socket;
    try { socket = new WebSocket(relay(code, get("region").value)); }
    catch { return tell("Check your room code and connection."); }
    const session = current = {socket, rate:video.playbackRate};
    const now = () => Math.round(performance.now());
    const started = now();
    let room, pingId = 0, pingAt = -5000, lastPong = started, shift = 0, requested = false;
    let lastStatus = 0, lastState = "", hold = 0, following = true, playing = false;
    const position = () => Math.max(0, Math.min(room.length || duration, Math.round(video.currentTime * 1000)));
    function send(message) {
      if (current === session && socket.readyState === 1) socket.send(JSON.stringify(message));
    }
    // During a scheduled start the local player can still be paused after
    // the relay accepted Play. A second press must cancel the scheduled
    // start, even when a guest reaches the start time before this player.
    let pendingPlay;
    session.toggle = () => {
      if (!room?.host || !room.length || room.phase === "waiting" || socket.readyState !== 1) return false;
      const running = pendingPlay ?? (room.phase === "playing");
      pendingPlay = !running;
      send(running ? {type:"pause", positionMs:position()} : {type:"play"});
      hold = now() + 1000;
      following = true;
      return true;
    };
    function tick() {
      if (current !== session) return;
      const t = now();
      if (t - lastPong > 15000 || (!room && t - started > 20000)) return leave("Relay timeout. Rejoin to retry.");
      if (socket.readyState !== 1) return;
      if (t - pingAt >= (pingId < 3 ? 500 : 5000)) {
        pingAt = t;
        send({type:"ping", id:++pingId});
      }
      if (!room) return;
      const buffering = video.seeking || video.readyState < 3;
      const state = !room.length ? "idle" : buffering ? "buffering" : "ready";
      if (state !== lastState || t - lastStatus >= 10000) {
        lastStatus = t;
        lastState = state;
        send({type:"status",epoch:room.epoch,player:state,offsetMs:0,
          match:room.length ? {state:"matched",deltaMs:duration-room.length} : null});
      }
      if (!room.length || buffering || playing || t < hold) return;
      pendingPlay = undefined;
      const clock = t + shift;
      const goal = target(room, clock);
      const running = !video.paused, here = position(), drift = Math.abs(here - goal.position);
      if (room.host && !following && clock >= room.atMs && room.phase !== "waiting" &&
          (running !== goal.playing || drift > 1600)) {
        const type = running === goal.playing ? "seek" : running ? "play" : "pause";
        send(type === "play" ? {type} : {type,positionMs:here});
        hold = t + 1000;
        following = true;
        return;
      }
      if (running && !goal.playing) video.pause();
      if (drift > 650) {
        video.currentTime = Math.min(duration, goal.position)/1000;
        hold = t + 750;
      }
      if (video.playbackRate !== room.rate) video.playbackRate = room.rate;
      if (!running && goal.playing) {
        playing = true;
        video.play().catch(() => {
          if (current === session) leave("Press Play on this device and rejoin.");
        }).finally(() => { playing = false; });
      }
      if (room.phase !== "playing" || goal.playing) following = false;
    }
    function sync() {
      try { tick(); } catch { if (current === session) leave("Could not synchronize this video."); }
    }
    socket.onmessage = ({data}) => {
      if (current !== session) return;
      try {
        check(typeof data === "string" && data.length <= 65536);
        const event = JSON.parse(data);
        if (event.type === "pong") {
          const t = now();
          if (event.id !== pingId || t - pingAt > 1500 || !natural(event.serverTime)) return;
          lastPong = t;
          shift = event.serverTime - (t + pingAt)/2;
          if (!requested) {
            requested = true;
            send({type:code ? "join" : "create",name,client:"Pleazyng-Web/1",...(code ? {code} : {})});
          }
          return;
        }
        if (event.type === "closed" || event.type === "error") return leave("Room closed or request declined.");
        if (!["joined","room"].includes(event.type)) return;
        check(requested);
        const next = snapshot(event,room,code,title,duration);
        if (next === room) return;
        if (room?.length && !next.length) return leave("The host cleared the video.");
        if (room?.epoch !== next.epoch) lastState = "";
        if (!next.host || next.epoch !== room?.epoch || next.phase === "waiting" ||
            (next.phase === "playing") === pendingPlay) pendingPlay = undefined;
        room = next;
        following = true;
        hold = 0;
        tell(room.code + " · " + room.count + " connected · " + (room.host ? "Hosting" : "Following host"));
        if (!code && event.type === "joined") {
          check(room.host);
          send({type:"setMedia",media:{kind:"video",title,durationMs:duration},positionMs:position()});
        }
        sync();
      } catch { leave("Check the room code, title and video duration."); }
    };
    socket.onclose = socket.onerror = () => {
      if (current === session) leave("Connection lost. Rejoin to retry.");
    };
    socket.onopen = sync;
    session.timer = setInterval(sync, 250);
    get("fields").disabled = true;
    get("leave").hidden = false;
    video.pause();
    tell("Connecting to the relay…");
  };
  return () => current?.toggle() ?? false;
}
