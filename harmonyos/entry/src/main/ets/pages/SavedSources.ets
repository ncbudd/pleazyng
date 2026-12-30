// SPDX-License-Identifier: GPL-3.0-or-later
export interface PublicSource {
  title: string;
  address: string;
  kind: string;
  favorite: boolean;
}

export function publicAddress(value: string): boolean {
  return value.length <= 1800 && /^https:\/\/[A-Za-z0-9.-]+(?::[0-9]{1,5})?(?:\/[^\s#\\]*)?$/i.test(value);
}

export function publicSource(title: string, address: string, kind: string, favorite: boolean): PublicSource {
  if (!publicAddress(address) || /[?#]/.test(address) || address.length > 480 ||
    !title.trim() || title.length > 80 || /:\/\/|[\x00-\x1f]/.test(title) ||
    !['feed', 'playlist', 'audio', 'video'].includes(kind)) throw new Error('Invalid public source');
  return { title: title.trim(), address: address, kind: kind, favorite: favorite };
}

export function savedSources(encoded: string): PublicSource[] {
  if (encoded.length > 16000) throw new Error('Saved library too large');
  const entries = JSON.parse(encoded) as PublicSource[];
  if (!Array.isArray(entries) || entries.length > 40) throw new Error('Invalid library');
  const seen = new Set<string>();
  const rows: PublicSource[] = [];
  for (const entry of entries) {
    if (!entry || typeof entry.address !== 'string' || typeof entry.title !== 'string' ||
      typeof entry.favorite !== 'boolean' || seen.has(entry.address)) throw new Error('Invalid saved item');
    rows.push(publicSource(entry.title, entry.address, entry.kind, entry.favorite));
    seen.add(entry.address);
  }
  return rows;
}

export function playlistSources(body: string, address: string): PublicSource[] {
  const rows: PublicSource[] = [];
  if (body.length > 2 * 1024 * 1024 || !publicAddress(address)) return rows;
  // Never hand individual HLS segments or keys to the user as tracks.
  if (/^\s*#EXT-X-/im.test(body)) {
    rows.push({ title: 'Play HLS stream', address: address, kind: 'video', favorite: false });
    return rows;
  }
  const seen = new Set<string>();
  const location = address.split('?')[0];
  const root = location.indexOf('/', 8);
  const origin = root < 0 ? location : location.slice(0, root);
  const base = root < 0 ? location + '/' : location.slice(0, location.lastIndexOf('/') + 1);
  let label = '';
  for (const raw of body.split(/\r?\n/)) {
    const line = raw.trim();
    if (!line) continue;
    if (line.startsWith('#EXTINF:')) {
      const split = line.indexOf(',');
      label = split < 0 ? '' : line.slice(split + 1).trim().slice(0, 120);
      continue;
    }
    if (line.startsWith('#')) continue;
    const name = label && !label.includes('://') ? label : 'Track ' + (rows.length + 1).toString();
    label = '';
    if (line.startsWith('//') || line.startsWith('?')) continue;
    let link = line;
    if (!line.includes(':')) link = line.startsWith('/') ? origin + line : base + line;
    if (!publicAddress(link) || seen.has(link)) continue;
    seen.add(link);
    const audio = /\.(mp3|m4a|m4b|flac|aac|ogg|opus|wav)(\?|$)/i.test(link);
    rows.push({ title: name, address: link, kind: audio ? 'audio' : 'video', favorite: false });
    if (rows.length === 300) break;
  }
  return rows;
}
