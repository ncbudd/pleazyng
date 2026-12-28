import { connection, http } from '@kit.NetworkKit';
import { util } from '@kit.ArkTS';
import { PrivateRoute } from './PrivateConnection';

interface Playback { Played?: boolean; PlayCount?: number; PlaybackPositionTicks?: number; UnplayedItemCount?: number; }
interface Item {
  Id: string; Name: string; MediaType?: string; IsFolder?: boolean; Type?: string;
  UserData?: Playback; RunTimeTicks?: number;
}
interface Items { Items: Item[]; TotalRecordCount?: number; }
interface User { Id: string; }
interface Login { AccessToken: string; User: User; }
interface Part { key: string; }
interface Version { Part: Part[]; videoCodec?: string; container?: string; duration?: number; }
interface PlexItem {
  key: string; title: string; type: string; ratingKey?: string; Media?: Version[];
  viewCount?: number; viewOffset?: number; duration?: number; leafCount?: number; viewedLeafCount?: number;
}
interface Container { Directory?: PlexItem[]; Metadata?: PlexItem[]; totalSize?: number; size?: number; }
interface PlexReply { MediaContainer: Container; }
export interface Entry { id: string; title: string; playable: boolean; watched?: boolean; }

function complete(played: boolean, position: number = 0, duration: number = 0): boolean {
  return played && (position <= 0 || (duration > 0 && position >= duration));
}

function plexWatched(item: PlexItem): boolean {
  if (['artist', 'photo', 'photoalbum', 'folder'].includes(item.type)) return false;
  const total = item.leafCount ?? 0;
  const played = total > 0 ? (item.viewedLeafCount ?? 0) >= total : (item.viewCount ?? 0) > 0;
  return complete(played, item.viewOffset, item.duration);
}

function userWatched(row: Item): boolean {
  const data = row.UserData;
  if (!data || ['MusicArtist', 'Photo', 'PhotoAlbum', 'Folder'].includes(row.Type ?? '')) return false;
  if ((data.UnplayedItemCount ?? 0) > 0) return false;
  return complete(data.Played ?? ((data.PlayCount ?? 0) > 0), data.PlaybackPositionTicks, row.RunTimeTicks);
}
export interface Page { entries: Entry[]; more: boolean; }

export class Library {
  private base: string;
  private plex: boolean;
  private secret: string = '';
  private userId: string = '';
  private alternate: Map<string, string> = new Map<string, string>();
  private finished: Set<string> = new Set<string>();

  markComplete(entry: Entry): void {
    if (entry.playable) this.finished.add(entry.id);
  }

  private device: string = util.generateRandomUUID();
  private privateRoute?: PrivateRoute;
  constructor(address: string, plex: boolean, privateRoute?: PrivateRoute) {
    const base = address.trim().replace(/\/+$/, '');
    if (!/^https?:\/\/[^\s/?#@]+(\/[^\s?#]*)?$/i.test(base)) throw new Error('Invalid server address');
    this.base = base;
    this.plex = plex;
    this.privateRoute = privateRoute;
  }

  headers(): Record<string, string> {
    const header: Record<string, string> = { 'Accept': 'application/json' };
    if (this.plex) header['X-Plex-Token'] = this.secret;
    else {
      header['Authorization'] = 'MediaBrowser Client="Pleazyng", Device="HarmonyOS", DeviceId="' +
        this.device + '", Version="1.0"' + (this.secret ? ', Token="' + this.secret + '"' : '');
    }
    return header;
  }

  private async request(path: string, body?: string): Promise<string> {
    const request = http.createHttp();
    try {
      const headers = this.headers();
      if (body) headers['Content-Type'] = 'application/json';
      const result = await request.request(this.base + path, {
        method: body ? http.RequestMethod.POST : http.RequestMethod.GET, header: headers,
        extraData: body, expectDataType: http.HttpDataType.STRING, readTimeout: 15000, connectTimeout: 10000,
        usingCache: false, maxLimit: 4194304,
        ...(this.privateRoute ? {
          usingProxy: { host: this.privateRoute.httpHost, port: this.privateRoute.httpPort } as connection.HttpProxy
        } : {})
      });
      if (result.responseCode !== 200 || typeof result.result !== 'string') throw new Error('Server request failed');
      return result.result;
    } finally { request.destroy(); }
  }

  async login(user: string, credential: string): Promise<void> {
    if (this.plex) { this.secret = credential; return; }
    const data = JSON.parse(await this.request('/Users/AuthenticateByName',
      JSON.stringify({ Username: user, Pw: credential }))) as Login;
    if (!data.User?.Id || !data.AccessToken || /["\r\n]/.test(data.AccessToken)) throw new Error('Sign in failed');
    this.userId = encodeURIComponent(data.User.Id);
    this.secret = data.AccessToken;
  }

  async browse(parent: string, start: number): Promise<Page> {
    const size = 60;
    if (this.plex) {
      const path = parent || '/library/sections';
      const data = (JSON.parse(await this.request(path + '?X-Plex-Container-Start=' + start +
        '&X-Plex-Container-Size=' + size)) as PlexReply).MediaContainer;
      const nodes = data.Metadata ?? data.Directory ?? [];
      const entries: Entry[] = [];
      for (let node of nodes) {
        if (!parent && /^\d+$/.test(node.key)) {
          entries.push({ id: '/library/sections/' + node.key + '/all', title: node.title, playable: false });
        } else if (node.Media?.length && node.Media[0].Part?.length) {
          const part = node.Media[0].Part[0].key;
          const duration = node.Media[0].duration ?? node.duration ?? 0;
          if (duration > 0 && node.Media[0].Part.length === 1) {
            for (let version of node.Media) {
              if (version.Part?.length !== 1 || version.container !== 'mp4' || version.videoCodec !== 'h264' ||
                  Math.abs((version.duration ?? 0) - duration) > 1000) continue;
              const key = version.Part[0].key;
              if (key !== part && /^\/library\/parts\/\d+\/\d+\/[\w-]+\.mp4$/i.test(key)) {
                this.alternate.set(part, key);
                break;
              }
            }
          }
          if (/^\/library\/parts\//.test(part)) entries.push({ id: part, title: node.title, playable: true, watched: this.finished.has(part) || plexWatched(node) });
        } else if (node.ratingKey && /^\d+$/.test(node.ratingKey)) {
          entries.push({ id: '/library/metadata/' + node.ratingKey + '/children', title: node.title, playable: false, watched: plexWatched(node) });
        }
      }
      return { entries: entries, more: nodes.length >= size && start + nodes.length < (data.totalSize ?? 0) };
    }
    const prefix = '/Users/' + this.userId;
    const data = JSON.parse(await this.request(!parent ? prefix + '/Views' :
      prefix + '/Items?ParentId=' + encodeURIComponent(parent) + '&SortBy=SortName&StartIndex=' + start +
      '&Limit=' + size)) as Items;
    const entries: Entry[] = [];
    for (let row of data.Items) {
      if (row.IsFolder || !parent) entries.push({ id: row.Id, title: row.Name, playable: false, watched: !!parent && userWatched(row) });
      else if (row.MediaType === 'Video' || row.MediaType === 'Audio') {
        const path = (row.MediaType === 'Audio' ? '/Audio/' : '/Videos/') + encodeURIComponent(row.Id) + '/stream?static=true';
        entries.push({ id: path, title: row.Name, playable: true, watched: this.finished.has(path) || userWatched(row) });
      }
    }
    return { entries: entries, more: !!parent && start + size < (data.TotalRecordCount ?? 0) };
  }

  fallbackUrl(entry: Entry): string {
    const other = this.alternate.get(entry.id);
    if (this.plex) return other ? this.routeUrl(other) : '';
    if (!/^\/Videos\/[\w-]+\/stream\?static=true$/.test(entry.id)) return '';
    return this.routeUrl(entry.id.split('/stream?')[0] + '/master.m3u8?VideoCodec=h264&AudioCodec=aac' +
      '&AllowVideoStreamCopy=false&VideoBitrate=12000000&DeviceId=' + this.device);
  }

  mediaUrl(entry: Entry): string { return this.routeUrl(entry.id); }

  private routeUrl(path: string): string {
    const address = new URL(this.base + path);
    if (!this.privateRoute) return address.href;
    return this.privateRoute.proxy + address.pathname.replace(/^\/+/, '') + address.search;
  }
}
