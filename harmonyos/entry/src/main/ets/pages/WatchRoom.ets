// SPDX-License-Identifier: GPL-3.0-or-later
import { webSocket } from '@kit.NetworkKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { media } from '@kit.MediaKit';

interface Participant { peerId: string; host: boolean; connected: boolean; }
interface Identity { peerId: string; }
interface Description { kind: string; title: string; durationMs: number; }
interface Match { state: string; deltaMs: number; }
interface Snapshot {
  code: string;
  participants: Participant[];
  epoch: number;
  rev: number;
  phase: string;
  rate: number;
  atMs: number;
  positionMs: number;
}
interface Incoming extends Snapshot {
  type: string;
  room: Snapshot;
  you: Identity;
  media?: Description | null;
  serverTime: number;
  id: number;
}
interface Outgoing {
  type: string;
  id?: number;
  name?: string;
  client?: string;
  code?: string;
  media?: Description;
  positionMs?: number;
  epoch?: number;
  player?: string;
  offsetMs?: number;
  match?: Match | null;
}

function natural(n: number): boolean {
  return Number.isSafeInteger(n) && n >= 0;
}

function label(s: string, max: number): boolean {
  return s.length > 0 && s.length <= max && !/[\x00-\x1f\x7f-\x9f\u061c\u200e\u200f\u202a-\u202e\u2066-\u2069]|:\/\//.test(s);
}

export function roomEndpoint(code: string, region: string): string {
  if (code) {
    if (!/^[23456789ABCDEFGHJKMNPQRSTUVWXYZ]{6}$/.test(code)) throw new Error('Invalid room code');
    region = '2345678'.includes(code[0]) ? 'na' : '9ABCDEF'.includes(code[0]) ? 'eu' :
      'GHJKMNP'.includes(code[0]) ? 'asia' : '';
  }
  if (!['na', 'eu', 'asia'].includes(region)) throw new Error('Unknown relay');
  return 'wss://' + region + '.relay.openwatch.party/v1/ws';
}

// Only a display name, manually supplied shared title, duration and room
// protocol fields leave the device. No private library metadata is needed.
export class WatchRoom {
  private socket?: webSocket.WebSocket;
  private room?: Snapshot;
  private timer: number = -1;
  private start: number = 0;
  private lastPong: number = 0;
  private ping: number = 0;
  private pingAt: number = 0;
  private shift: number = 0;
  private requested: boolean = false;
  private peer: string = '';
  private host: boolean = false;
  private length: number = 0;
  private hold: number = 0;
  private reportAt: number = 0;
  private busy: boolean = false;
  private opened: boolean = false;
  private name: string;
  private title: string;
  private code: string;
  private region: string;
  private player: media.AVPlayer;
  private duration: number;
  private notice: (message: string, left: boolean) => void;

  constructor(player: media.AVPlayer, name: string, title: string, code: string, region: string,
    notice: (message: string, left: boolean) => void) {
    this.player = player;
    this.duration = Math.floor(player.duration);
    this.name = name.trim();
    this.title = title.trim();
    this.code = code.replace(/[-\s]/g, '').toUpperCase();
    this.region = region;
    this.notice = notice;
  }

  open(): void {
    if (!label(this.name, 32) || !label(this.title, 512) || !natural(this.duration) ||
      this.duration < 1 || this.duration > 604800000 || this.socket) throw new Error('Invalid source');
    const url = roomEndpoint(this.code, this.region);
    const socket = webSocket.createWebSocket();
    this.socket = socket;
    this.start = this.lastPong = Date.now();
    socket.on('open', () => {
      if (this.socket !== socket) return;
      this.opened = true;
      this.tick();
    });
    socket.on('error', () => this.leave('Relay unavailable. Rejoin to retry.'));
    socket.on('close', () => this.leave('Room connection closed.'));
    socket.on('message', (err: BusinessError, data: string | ArrayBuffer) => {
      if (this.socket !== socket) return;
      try {
        if (err || typeof data !== 'string' || data.length > 65536) throw new Error('Invalid message');
        this.receive(JSON.parse(data) as Incoming);
      } catch (_) { this.leave('Check the room code, title and video duration. Rooms require normal playback speed.'); }
    });
    this.timer = setInterval(() => this.tick(), 250);
    this.notice('Connecting to the relay…', false);
    socket.connect(url).then((ok: boolean) => {
      if (!ok) this.leave('Relay refused the connection.');
    }).catch(() => this.leave('Relay unavailable.'));
  }

  leave(message: string = 'Left the room.'): void {
    const socket = this.socket;
    if (!socket) return;
    this.socket = undefined;
    clearInterval(this.timer);
    if (this.opened) socket.send('{"type":"leave"}').catch(() => {});
    socket.close().catch(() => {});
    this.notice(message, true);
  }

  private send(message: Outgoing): void {
    this.socket?.send(JSON.stringify(message)).then((ok: boolean) => {
      if (!ok) this.leave('Relay connection lost.');
    }).catch(() => this.leave('Relay connection lost.'));
  }

  private position(): number {
    return Math.max(0, Math.min(this.length || this.duration, Math.floor(this.player.currentTime)));
  }

  control(at: number = -1): void {
    if (!this.room || !this.host || !this.length) return;
    if (at >= 0) this.send({ type: 'seek', positionMs: Math.min(this.length, Math.floor(at)) });
    else if (this.room.phase === 'playing') this.send({ type: 'pause', positionMs: this.position() });
    else this.send({ type: 'play' });
  }

  private receive(data: Incoming): void {
    const now = Date.now();
    if (data.type === 'pong') {
      if (data.id !== this.ping || !natural(data.serverTime) || now - this.pingAt > 1500) return;
      this.lastPong = now;
      this.shift = data.serverTime - (now + this.pingAt) / 2;
      if (!this.requested) {
        this.requested = true;
        const hello: Outgoing = { type: this.code ? 'join' : 'create', name: this.name, client: 'Pleazyng-Harmony/1' };
        if (this.code) hello.code = this.code;
        this.send(hello);
      }
      return;
    }
    if (data.type === 'error' || data.type === 'closed') {
      this.leave('Room closed or request declined.');
      return;
    }
    const joined = data.type === 'joined';
    if (!joined && data.type !== 'room') return;
    if (!this.requested || joined !== !this.room) throw new Error('Unexpected membership');
    const r: Snapshot = joined ? data.room : data;
    if (!natural(r.rev) || !r.rev || !natural(r.epoch)) throw new Error('Bad revision');
    if (this.room && (r.rev <= this.room.rev || r.epoch < this.room.epoch)) return;
    roomEndpoint(r.code, '');
    if (joined) this.peer = data.you.peerId;
    if ((joined && data.code !== r.code) || (this.code && this.code !== r.code) ||
      (this.room && r.code !== this.room.code) || !Array.isArray(r.participants) ||
      !natural(r.atMs) || !natural(r.positionMs) || r.rate !== 1 ||
      !['idle', 'paused', 'waiting', 'playing'].includes(r.phase)) throw new Error('Bad room');
    const seen = new Set<string>();
    let hosts = 0;
    let count = 0;
    let present = false;
    for (const p of r.participants) {
      if (typeof p.peerId !== 'string' || !/^[\w-]{1,16}$/.test(p.peerId) || seen.has(p.peerId) ||
        typeof p.host !== 'boolean' || typeof p.connected !== 'boolean') throw new Error('Bad peer');
      seen.add(p.peerId);
      if (p.host) hosts++;
      if (p.connected) count++;
      if (p.peerId === this.peer) { present = p.connected; this.host = p.host; }
    }
    if (!present || hosts !== 1 || (joined && !this.code && !this.host)) throw new Error('Invalid host');
    if (r.epoch !== this.room?.epoch) {
      const copy = data.media;
      if (copy === null && this.length === 0) this.length = 0;
      else if (copy && ['video', 'movie', 'episode'].includes(copy.kind) && copy.title === this.title &&
        natural(copy.durationMs) && copy.durationMs > 0 && copy.durationMs <= 604800000 &&
        Math.abs(copy.durationMs - this.duration) <= 1500) this.length = copy.durationMs;
      else throw new Error('Different copy');
      this.reportAt = 0;
    }
    if ((r.phase === 'idle') !== !this.length || r.positionMs > this.length) throw new Error('Invalid timeline');
    this.room = r;
    this.notice(r.code + ' · ' + count.toString() + ' connected · ' + (this.host ? 'Hosting' : 'Following host'), false);
    if (joined && !this.code) {
      const info: Description = { kind: 'video', title: this.title, durationMs: this.duration };
      this.send({ type: 'setMedia', media: info, positionMs: this.position() });
    }
    this.hold = 0;
    this.tick();
  }

  private tick(): void {
    const t = Date.now();
    if (!this.socket) return;
    if (t - this.lastPong > 15000 || (!this.room && t - this.start > 20000)) {
      this.leave('Relay timeout. Rejoin to retry.');
      return;
    }
    if (!this.opened) return;
    try {
      if (t - this.pingAt >= (this.ping < 3 ? 500 : 5000)) {
        this.pingAt = t;
        this.send({ type: 'ping', id: ++this.ping });
      }
      const room = this.room;
      if (!room || !this.length) return;
      if (t - this.reportAt >= 10000) {
        this.reportAt = t;
        const match: Match = { state: 'matched', deltaMs: this.duration - this.length };
        this.send({ type: 'status', epoch: room.epoch, player: 'ready', offsetMs: 0, match: match });
      }
      if (this.busy || t < this.hold) return;
      const clock = t + this.shift;
      const play = room.phase === 'playing' && clock >= room.atMs;
      const at = Math.min(this.duration, room.positionMs + (play ? Math.floor(clock - room.atMs) : 0));
      if (Math.abs(at - this.position()) > 650) {
        this.player.seek(at, media.SeekMode.SEEK_CLOSEST);
        this.hold = t + 900;
      }
      if (play !== (this.player.state === 'playing')) {
        this.busy = true;
        const action = play ? this.player.play() : this.player.pause();
        action.catch(() => this.leave('Could not synchronize playback.')).finally(() => { this.busy = false; });
      }
    } catch (_) { this.leave('Could not synchronize playback.'); }
  }
}
