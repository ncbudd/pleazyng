// SPDX-License-Identifier: GPL-3.0-or-later
import { fileIo as fs } from '@kit.CoreFileKit';
import { http } from '@kit.NetworkKit';
import { TransportStream } from './TransportStream';
import { util } from '@kit.ArkTS';
import { PublicSource, publicSource } from './SavedSources';

export interface OfflineFile {
  key: string;
  title: string;
  audio: boolean;
  size: number;
}

const fileLimit: number = 32 * 1024 * 1024;
const maxTotal: number = 256 * 1024 * 1024;
const filePattern = /^([0-9a-f-]{36})-(audio|video)-([^/\\\x00-\x1f]{1,48})\.(mp3|m4a|m4b|mp4|webm|ogg|flac|wav|opus|aac|ts)$/;

export function canRecord(entry: PublicSource): boolean {
  const safe = publicSource(entry.title, entry.address, entry.kind, false);
  return safe.kind === 'video' && /\.(ts|m3u8)$/i.test(safe.address);
}

function localTitle(entry: PublicSource): string {
  return entry.title.trim().replace(/[/\\:*?"<>|]/g, '_').slice(0, 48).replace(/[\ud800-\udbff]$/, '');
}

export function extension(entry: PublicSource): string {
  const safe = publicSource(entry.title, entry.address, entry.kind, false);
  if (safe.kind !== 'audio' && safe.kind !== 'video') return '';
  const match = /\.(mp3|m4a|m4b|mp4|webm|ogg|flac|wav|opus|aac)$/i.exec(safe.address);
  return match ? match[1].toLowerCase() : '';
}

// The directory is the index. A rename publishes one complete file. No
// network location, token, server id or resumable transfer state is stored.
export class OfflineFiles {
  private directory: string;
  private active?: http.HttpRequest;
  private capture?: TransportStream;

  constructor(files: string) {
    this.directory = files + '/public-downloads';
    if (!fs.accessSync(this.directory)) fs.mkdirSync(this.directory);
  }

  list(): OfflineFile[] {
    const rows: OfflineFile[] = [];
    for (const key of fs.listFileSync(this.directory)) {
      const match = filePattern.exec(key);
      if (!match) continue;
      const file = fs.statSync(this.directory + '/' + key);
      if (!file.isFile() || file.size < 1 || file.size > fileLimit) continue;
      rows.push({ key: key, audio: match[2] === 'audio', title: match[3], size: file.size });
    }
    return rows.sort((a: OfflineFile, b: OfflineFile): number => a.title.localeCompare(b.title));
  }

  path(key: string): string {
    if (!filePattern.test(key)) throw new Error('Unknown file');
    return this.directory + '/' + key;
  }

  remove(key: string): void {
    fs.unlinkSync(this.path(key));
  }

  cancel(): void {
    this.capture?.stop(false);
    const old = this.active;
    this.active = undefined;
    old?.destroy();
  }

  stopRecording(): void {
    this.capture?.stop(true);
  }

  async record(entry: PublicSource, cache: string, progress: (size: number) => void, milliseconds: number = 1800000): Promise<void> {
    if (this.active || this.capture || !canRecord(entry)) throw new Error('Choose a direct video transport stream');
    const copies = this.list();
    if (copies.length >= 32) throw new Error('Library full');
    let remaining = maxTotal;
    for (const row of copies) remaining -= row.size;
    const id = util.generateRandomUUID().toLowerCase();
    const target = this.path(id + '-video-' + localTitle(entry) + '.ts');
    const stage = cache + '/capture-' + id + '.part';
    const file = fs.openSync(stage, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
    const capture = new TransportStream(file.fd, Math.min(fileLimit, remaining), progress);
    this.capture = capture;
    try {
      let size: number = 0;
      try {
        size = await capture.capture(entry.address, milliseconds);
        await fs.fsync(file.fd);
      } finally { fs.closeSync(file); }
      if (capture.cancelled() || fs.statSync(stage).size !== size) throw new Error('Incomplete recording');
      fs.renameSync(stage, target);
    } finally {
      this.capture = undefined;
      try { fs.unlinkSync(stage); } catch (_) {}
    }
  }

  async download(entry: PublicSource, cache: string): Promise<void> {
    const ext = extension(entry);
    if (this.active || this.capture || !ext) throw new Error('Choose a direct audio or video file');
    const id = util.generateRandomUUID().toLowerCase();
    const title = localTitle(entry);
    const target = this.path(id + '-' + entry.kind + '-' + title + '.' + ext);
    const stage = cache + '/media-' + id + '.part';
    const request = http.createHttp();
    this.active = request;
    try {
      const response = await request.request(entry.address, {
        method: http.RequestMethod.GET, usingCache: false, maxLimit: fileLimit,
        expectDataType: http.HttpDataType.ARRAY_BUFFER, connectTimeout: 10000, readTimeout: 120000
      });
      if (this.active !== request || response.responseCode !== 200 || !(response.result instanceof ArrayBuffer)) {
        throw new Error('Download unavailable');
      }
      const data = response.result as ArrayBuffer;
      const size = data.byteLength;
      const headers = response.header as Record<string, string>;
      const declared = headers['content-length'] ?? headers['Content-Length'];
      const mime = (headers['content-type'] ?? headers['Content-Type'] ?? '').toLowerCase().split(';')[0].trim();
      const existing = this.list();
      let total = size;
      for (const file of existing) total += file.size;
      if (size < 1 || size > fileLimit || total > maxTotal || existing.length >= 32 ||
        (declared !== undefined && Number(declared) !== size) ||
        (mime && !/^(audio|video)\//.test(mime) && mime !== 'application/octet-stream')) {
        throw new Error('Check media type and available storage');
      }
      const file = fs.openSync(stage, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
      try {
        if (await fs.write(file.fd, data) !== size) throw new Error('Short write');
        await fs.fsync(file.fd);
      } finally { fs.closeSync(file); }
      if (this.active !== request) throw new Error('Cancelled');
      fs.renameSync(stage, target);
    } finally {
      try { fs.unlinkSync(stage); } catch (_) {}
      if (this.active === request) {
        this.active = undefined;
        request.destroy();
      }
    }
  }
}
