// SPDX-License-Identifier: GPL-3.0-or-later
import { fileIo as fs } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { recordingList } from './RecordingPlaylist';
import { http } from '@kit.NetworkKit';

// A network event need not start or end at a packet boundary. Keep the
// uncommitted packet and a small batch of whole packets between callbacks.
const packetBytes: number = 188;
const batchBytes: number = packetBytes * 256;
const queueLimit: number = 2 * 1024 * 1024;

export class TransportStream {
  private batch: Uint8Array = new Uint8Array(batchBytes);
  private used: number = 0;
  private accepted: number = 0;
  private pending: number = 0;
  private skipped: number = 0;
  private playlist: boolean = false;
  private hasAssociation: boolean = false;
  private hasMap: boolean = false;
  private hasVideo: boolean = false;
  private failed: boolean = false;
  private stopped: boolean = false;
  private discarded: boolean = false;
  private finish?: (save: boolean) => void;
  private writes: Promise<void> = Promise.resolve();
  private fd: number;
  private limit: number;
  private progress: (size: number) => void;

  constructor(fd: number, limit: number, progress: (size: number) => void) {
    this.fd = fd;
    this.limit = Math.floor(limit / packetBytes) * packetBytes;
    this.progress = progress;
  }

  cancelled(): boolean {
    return this.discarded;
  }

  stop(save: boolean): void {
    this.stopped = true;
    if (!save) this.discarded = true;
    this.finish?.(save);
  }

  // Only publish after the first program association table, a program map
  // and a video PES start. Ignore any incomplete final packet on manual stop.
  private packet(offset: number): boolean {
    const b = this.batch;
    const end = offset + packetBytes;
    const flags = b[offset + 3];
    if (b[offset] !== 0x47 || (b[offset + 1] & 0x80) || (flags & 0xc0) || !(flags & 0x30)) {
      throw new Error('Invalid or scrambled transport packet');
    }
    const pid = ((b[offset + 1] & 31) << 8) | b[offset + 2];
    let cursor = offset + 4;
    if (flags & 0x20) cursor += 1 + b[cursor];
    if (((flags & 0x30) === 0x20 && cursor !== end) || cursor > end || (cursor === end && (flags & 0x10))) throw new Error('Invalid adaptation field');
    let association = false;
    if ((flags & 0x10) && (b[offset + 1] & 0x40) && cursor + 4 <= end) {
      const table = cursor + 1 + b[cursor];
      if (table + 8 <= end && (b[table + 1] & 0x80)) {
        association = pid === 0 && b[table] === 0;
        if (association) this.hasAssociation = true;
        if (this.hasAssociation && pid !== 0 && b[table] === 2) this.hasMap = true;
      }
      if (this.hasMap && pid !== 0 && b[cursor] === 0 && b[cursor + 1] === 0 &&
        b[cursor + 2] === 1 && (b[cursor + 3] & 0xf0) === 0xe0) this.hasVideo = true;
    }
    if (!this.playlist && this.accepted === 0 && !association) {
      this.skipped += packetBytes;
      if (this.skipped > queueLimit) throw new Error('No program association');
      return false;
    }
    return true;
  }

  private flush(): void {
    if (this.used === 0) return;
    if (this.pending + this.used > queueLimit) throw new Error('Slow storage');
    const bytes = this.batch.slice(0, this.used).buffer as ArrayBuffer;
    this.pending += this.used;
    this.used = 0;
    this.writes = this.writes.then(async (): Promise<void> => {
      try {
        if (!this.discarded && await fs.write(this.fd, bytes) !== bytes.byteLength) throw new Error('Short write');
      } catch (_) {
        this.failed = true;
        this.stop(false);
      } finally {
        this.pending -= bytes.byteLength;
      }
    });
    this.progress(this.accepted);
  }

  private receive(data: ArrayBuffer): void {
    const bytes = new Uint8Array(data);
    let start = 0;
    while (start < bytes.length) {
      const n = Math.min(packetBytes - (this.used % packetBytes), bytes.length - start);
      this.batch.set(bytes.subarray(start, start + n), this.used);
      start += n;
      this.used += n;
      if (this.used % packetBytes !== 0) continue;
      if (!this.packet(this.used - packetBytes)) {
        this.used -= packetBytes;
        continue;
      }
      this.accepted += packetBytes;
      if (this.used === batchBytes) this.flush();
      if (this.accepted >= this.limit) {
        this.stop(true);
        return;
      }
    }
  }

  private async hlsObject(address: string, limit: number): Promise<ArrayBuffer> {
    const request = http.createHttp();
    try {
      return await new Promise<ArrayBuffer>((resolve: (value: ArrayBuffer) => void, reject: (error: Error) => void) => {
        this.finish = (save: boolean): void => {
          if (save) resolve(new ArrayBuffer(0));
          else reject(new Error('Capture discarded'));
        };
        let received = false;
        request.on('headersReceive', (raw: Object): void => {
          const fields = raw as Record<string, string>;
          if (received || fields['location'] || fields['Location']) reject(new Error('Unexpected redirect'));
          received = true;
        });
        request.request(address, {
          method: http.RequestMethod.GET, usingCache: false, maxLimit: limit,
          header: { 'Accept-Encoding': 'identity' },
          expectDataType: http.HttpDataType.ARRAY_BUFFER, connectTimeout: 10000, readTimeout: 20000
        }).then((response: http.HttpResponse): void => {
          const fields = response.header as Record<string, string>;
          const length = fields['content-length'] ?? fields['Content-Length'];
          const bytes = response.result;
          if (response.responseCode !== 200 || !(bytes instanceof ArrayBuffer) || !bytes.byteLength ||
            bytes.byteLength > limit || (length !== undefined && Number(length) !== bytes.byteLength)) {
            reject(new Error('Incomplete HLS response'));
            return;
          }
          resolve(bytes);
        }).catch(() => reject(new Error('Stream unavailable')));
      });
    } finally {
      this.finish = undefined;
      request.destroy();
    }
  }

  private async capturePlaylist(address: string, remaining: number): Promise<number> {
    this.playlist = true;
    let next = -1;
    let stale = 0;
    const deadline = setTimeout(() => this.stop(true), remaining);
    try {
      while (!this.stopped && remaining > 0 && this.accepted < this.limit) {
        const raw = await this.hlsObject(address, 256 * 1024);
        if (this.stopped) break;
        const text = util.TextDecoder.create('utf-8', { fatal: true }).decodeToString(new Uint8Array(raw));
        const list = recordingList(address, text, next);
        stale = list.segments.length ? 0 : stale + 1;
        if (stale > 8) throw new Error('Stalled playlist');
        next = list.next;
        for (const segment of list.segments) {
          if (this.stopped || segment.milliseconds > remaining) {
            remaining = 0;
            break;
          }
          const data = await this.hlsObject(segment.address, 16 * 1024 * 1024);
          if (this.stopped) break;
          if (data.byteLength % packetBytes) throw new Error('Partial segment');
          if (this.accepted + data.byteLength > this.limit) {
            remaining = 0;
            break;
          }
          // A complete segment has arrived. Drain the existing bounded TS
          // writer between batches, including on a manual stop during a write.
          for (let offset = 0; offset < data.byteLength; offset += batchBytes) {
            this.receive(data.slice(offset, Math.min(offset + batchBytes, data.byteLength)));
            this.flush();
            await this.writes;
            if (this.failed || this.discarded) throw new Error('Write cancelled');
          }
          remaining -= segment.milliseconds;
        }
        if (list.ended || this.stopped || !remaining || this.accepted >= this.limit) break;
        await new Promise<void>((resolve: () => void) => {
          const timer = setTimeout(resolve, list.refresh);
          this.finish = (save: boolean): void => {
            clearTimeout(timer);
            resolve();
          };
        });
        this.finish = undefined;
      }
    } finally {
      clearTimeout(deadline);
      this.finish = undefined;
      await this.writes;
    }
    if (!this.hasVideo || this.discarded || this.failed) throw new Error('No complete recording');
    return this.accepted;
  }

  async capture(address: string, milliseconds: number = 1800000): Promise<number> {
    if (!(milliseconds > 0 && milliseconds <= 1800000)) throw new Error('Invalid recording window');
    if (this.limit < 3 * packetBytes) throw new Error('No room for recording');
    if (/\.m3u8$/i.test(address)) return this.capturePlaylist(address, milliseconds);
    const request = http.createHttp();
    let headers = false;
    let end = false;
    let success = false;
    let closed = false;
    let timer: number = -1;
    try {
      const publish = await new Promise<boolean>((resolve: (value: boolean) => void) => {
        this.finish = (save: boolean): void => {
          if (closed) return;
          closed = true;
          resolve(save && headers && this.hasVideo && !this.failed);
        };
        timer = setTimeout(() => this.stop(true), milliseconds);
        request.on('headersReceive', (raw: Object): void => {
          if (closed) return;
          const fields = raw as Record<string, string>;
          const mime = (fields['content-type'] ?? fields['Content-Type'] ?? '').toLowerCase().split(';')[0].trim();
          if (headers || (mime !== 'video/mp2t' && mime !== 'application/octet-stream' && mime !== 'video/mpeg')) {
            this.stop(false);
            return;
          }
          for (const key of Object.keys(fields)) {
            if (/^HTTP\//i.test(key) && !/^HTTP\/\S+ 200( |$)/i.test(key)) {
              this.stop(false);
              return;
            }
          }
          headers = true;
        });
        request.on('dataReceive', (data: ArrayBuffer): void => {
          if (closed) return;
          if (!headers || end) {
            this.stop(false);
            return;
          }
          try { this.receive(data); } catch (_) { this.stop(false); }
        });
        // The response promise and the last data callback can arrive in
        // either order. A failed request must never auto-save a partial clip.
        request.on('dataEnd', (): void => {
          end = true;
          if (success) this.stop(this.used % packetBytes === 0);
        });
        request.requestInStream(address, {
          method: http.RequestMethod.GET, usingCache: false, connectTimeout: 10000, readTimeout: 1810000
        }).then((status: number): void => {
          if (closed) return;
          success = status === 200;
          if (!success || end) this.stop(success && this.used % packetBytes === 0);
        }).catch(() => {
          if (!closed) this.stop(false);
        });
      });
      if (!publish) throw new Error('Recording not saved');
      this.used -= this.used % packetBytes;
      this.flush();
    } finally {
      closed = true;
      this.finish = undefined;
      if (timer !== -1) clearTimeout(timer);
      try { request.destroy(); } finally { await this.writes; }
    }
    if (this.failed || this.discarded) throw new Error('Recording interrupted');
    return this.accepted;
  }
}
