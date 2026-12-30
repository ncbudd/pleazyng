import { convertxml } from '@kit.ArkTS';
import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { PublicSource, publicSource, savedSources, publicAddress, playlistSources } from './SavedSources';
import { canRecord, extension, OfflineFile, OfflineFiles } from './OfflineFiles';
import { http } from '@kit.NetworkKit';

interface RssNode {
  _name?: string;
  _text?: string;
  _cdata?: string;
  _attributes?: RssAttributes;
  _elements?: RssNode[];
}

interface RssAttributes {
  url?: string;
  href?: string;
  rel?: string;
  type?: string;
}

interface Episode {
  title: string;
  address: string;
  kind: string;
}

const maxFeedBytes: number = 2 * 1024 * 1024;

function episodesFromRss(text: string): Episode[] {
  if (text.length > maxFeedBytes || /<!\s*(DOCTYPE|ENTITY)/i.test(text)) {
    throw new Error('Unsupported feed');
  }
  const document = new convertxml.ConvertXML().convertToJSObject(text) as RssNode;
  const root = document._elements?.find((node: RssNode): boolean => node._name === 'rss' || node._name === 'feed');
  const atom = root?._name === 'feed';
  const channel = atom ? root : root?._elements?.find((node: RssNode): boolean => node._name === 'channel');
  if (!channel) throw new Error('Feed has no channel');
  const result: Episode[] = [];
  const seen = new Set<string>();
  for (const item of channel._elements ?? []) {
    if (item._name !== (atom ? 'entry' : 'item') || !item._elements) continue;
    const enclosure = item._elements.find((node: RssNode): boolean => {
      if (atom && node._attributes?.rel !== 'enclosure') return false;
      const address = (atom ? node._attributes?.href : node._attributes?.url) ?? '';
      return node._name === (atom ? 'link' : 'enclosure') && publicAddress(address) &&
        (node._attributes?.type ?? '').toLowerCase().startsWith('audio/');
    });
    const address = (atom ? enclosure?._attributes?.href : enclosure?._attributes?.url) ?? '';
    if (!address || seen.has(address)) continue;
    const title = item._elements.find((node: RssNode): boolean => node._name === 'title');
    let label = '';
    for (const part of title?._elements ?? []) label += part._text ?? part._cdata ?? '';
    result.push({ title: label.trim().slice(0, 200) || 'Podcast episode', address: address, kind: 'audio' });
    seen.add(address);
    if (result.length >= 100) break;
  }
  return result;
}

@Component
export struct PodcastBrowser {
  @Prop @Watch('pageVisibilityChanged') pageActive: boolean = false;
  onPlay: (address: string, title: string, audio: boolean, finished: () => void) => void = () => {};
  onLocal: (path: string, title: string, audio: boolean) => void = () => {};
  private active?: http.HttpRequest;
  private files?: OfflineFiles;
  @State private copies: OfflineFile[] = [];
  @State private downloading: boolean = false;
  @State private recording: boolean = false;
  @State private waiting: boolean = false;
  @State private delayMinutes: string = '0';
  @State private clipMinutes: string = '30';
  private cancelWait?: () => void;
  @State private stopping: boolean = false;
  @State private offlineReady: boolean = false;
  private downloadId: number = 0;
  private store?: preferences.Preferences;
  private alive: boolean = false;
  @State private sources: PublicSource[] = [];
  @State private kind: string = 'feed';
  @State private name: string = '';
  @State private query: string = '';
  @State private starred: boolean = false;
  @State private ready: boolean = false;
  @State private writing: boolean = false;
  @State address: string = '';
  @State status: string = '';
  @State loading: boolean = false;
  @State episodes: Episode[] = [];
  @State private finished: string[] = [];

  aboutToAppear(): void {
    this.alive = true;
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const files = new OfflineFiles(ctx.filesDir);
      this.copies = files.list();
      this.files = files;
      this.offlineReady = true;
    } catch (_) { this.status = 'Offline storage unavailable.'; }
    this.restore();
  }

  // The parent uses Visibility.None rather than unmounting this component.
  // Cancel the network task even when aboutToDisappear is not called.
  private pageVisibilityChanged(): void {
    if (this.pageActive) return;
    if (this.recording || this.downloading) {
      this.status = this.recording ? 'Recording discarded when you left the page.' : 'Download stopped.';
      this.downloadId++;
      this.downloading = false;
      this.stopping = this.recording;
      this.cancelWait?.();
      this.files?.cancel();
    }
    const request = this.active;
    this.active = undefined;
    this.loading = false;
    request?.destroy();
  }

  private waitForStart(start: number, title: string): Promise<void> {
    return new Promise<void>((resolve: () => void) => {
      let timer: number = -1;
      const done = (): void => {
        if (timer !== -1) clearTimeout(timer);
        this.cancelWait = undefined;
        resolve();
      };
      this.cancelWait = done;
      const tick = (): void => {
        const ms = start - Date.now();
        if (ms <= 0) {
          done();
          return;
        }
        this.status = 'Recording ' + title + ' in ' + Math.ceil(ms / 1000) + ' seconds. Keep this page open.';
        timer = setTimeout(tick, Math.min(ms, 1000));
      };
      tick();
    });
  }

  private discardRecording(): void {
    this.downloadId++;
    this.stopping = true;
    this.status = this.waiting ? 'Timer cancelled.' : 'Recording discarded.';
    this.cancelWait?.();
    this.files?.cancel();
  }

  private async record(entry: PublicSource): Promise<void> {
    const files = this.files;
    if (!this.pageActive || !files || this.downloading || this.recording) return;
    const delay = Number(this.delayMinutes);
    const length = Number(this.clipMinutes);
    if (!/^\d{1,4}$/.test(this.delayMinutes) || delay > 1440 ||
      !/^\d{1,2}$/.test(this.clipMinutes) || length < 1 || length > 30) {
      this.status = 'Set start in minutes from 0 to 1440 and length from 1 to 30.';
      return;
    }
    const start = Date.now() + delay * 60000;
    const end = start + length * 60000;
    this.recording = true;
    this.stopping = false;
    const id = ++this.downloadId;
    let last = -1;
    try {
      if (delay > 0) {
        this.waiting = true;
        await this.waitForStart(start, entry.title);
        if (!this.alive || !this.pageActive || this.downloadId !== id) return;
        this.waiting = false;
      }
      const remaining = end - Date.now();
      if (remaining <= 0) {
        this.status = 'The recording window has passed.';
        return;
      }
      this.status = 'Connecting to ' + entry.title + '…';
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      await files.record(entry, ctx.cacheDir, (bytes: number): void => {
        const mb = Math.floor(bytes / 1048576);
        if (this.alive && this.downloadId === id && mb !== last && !this.stopping) {
          last = mb;
          this.status = 'Recording ' + entry.title + ' · ' + (bytes / 1048576).toFixed(1) + ' MiB. Keep this page open.';
        }
      }, Math.min(length * 60000, remaining));
      if (this.alive && this.downloadId === id) {
        this.copies = files.list();
        this.status = 'Recording saved for offline playback.';
      }
    } catch (_) {
      if (this.alive && this.downloadId === id) this.status =
        'Recording failed. Check storage and the public TS stream or clear HLS media playlist.';
    } finally {
      if (this.alive && this.files === files) {
        this.stopping = false;
        this.waiting = false;
        this.recording = false;
      }
    }
  }

  private async download(entry: PublicSource): Promise<void> {
    const files = this.files;
    if (!this.pageActive || !files || this.downloading || this.recording) return;
    this.downloading = true;
    const id = ++this.downloadId;
    this.status = 'Downloading ' + entry.title + '…';
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      await files.download(entry, ctx.cacheDir);
      if (this.alive && this.downloadId === id) {
        this.copies = files.list();
        this.status = 'Saved for offline playback.';
      }
    } catch (_) {
      if (this.alive && this.downloadId === id) this.status =
        'Could not download. Check direct file access, storage and the 32 MiB file limit.';
    } finally { if (this.alive && this.downloadId === id) this.downloading = false; }
  }

  private playOffline(row: OfflineFile): void {
    if (this.files) this.onLocal(this.files.path(row.key), row.title, row.audio);
  }

  private deleteOffline(row: OfflineFile): void {
    const files = this.files;
    if (!files) return;
    try {
      files.remove(row.key);
      this.copies = files.list();
      this.status = 'Deleted the offline copy.';
    } catch (_) { this.status = 'Could not delete this copy.'; }
  }

  private async restore(): Promise<void> {
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const store = await preferences.getPreferences(context, { name: 'public-media' });
      if (!this.alive) return;
      this.sources = savedSources(store.getSync('sources', '[]') as string);
      this.store = store;
      this.ready = true;
    } catch (_) {
      if (this.alive) this.status = 'Cannot read saved media. You can still open a source.';
    }
  }

  private async commit(next: PublicSource[]): Promise<void> {
    const store = this.store;
    if (!store || this.writing) return;
    this.writing = true;
    try {
      const text = JSON.stringify(next);
      const checked = savedSources(text);
      store.putSync('sources', text);
      await store.flush();
      if (!this.alive) return;
      this.sources = checked;
      this.status = 'Saved media updated.';
    } catch (_) {
      try { store.putSync('sources', JSON.stringify(this.sources)); } catch (_) {}
      if (this.alive) this.status = 'Could not update the library. Check space or remove a source.';
    } finally {
      if (this.alive) this.writing = false;
    }
  }

  private save(): void {
    try {
      const link = this.address.trim();
      const prior = this.sources.find((row: PublicSource): boolean => row.address === link);
      const entry = publicSource(this.name, link, this.kind, prior?.favorite ?? false);
      const next = this.sources.filter((row: PublicSource): boolean => row.address !== link);
      next.push(entry);
      this.query = '';
      this.starred = false;
      this.commit(next);
    } catch (_) {
      this.status = 'Name a public HTTPS source without query parameters. Open private links once.';
    }
  }

  private favorite(entry: PublicSource): void {
    const next = this.sources.map((row: PublicSource): PublicSource =>
      row.address === entry.address ? publicSource(row.title, row.address, row.kind, !row.favorite) : row);
    this.commit(next);
  }

  private matches(): PublicSource[] {
    return this.sources.filter((row: PublicSource): boolean => (!this.starred || row.favorite) &&
      row.title.toLowerCase().includes(this.query.trim().toLowerCase()));
  }

  private openSaved(entry: PublicSource): void {
    this.name = entry.title;
    this.address = entry.address;
    this.kind = entry.kind;
    this.load();
  }

  private play(entry: Episode): void {
    this.onPlay(entry.address, entry.title, entry.kind === 'audio', () => {
      if (this.alive && !this.finished.includes(entry.address)) {
        this.finished = this.finished.slice(-199).concat([entry.address]);
      }
    });
  }

  aboutToDisappear(): void {
    this.alive = false;
    this.cancelWait?.();
    this.waiting = false;
    this.recording = false;
    this.stopping = false;
    this.downloadId++;
    this.downloading = false;
    this.files?.cancel();
    const request = this.active;
    this.active = undefined;
    request?.destroy();
  }

  private async load(): Promise<void> {
    const link = this.address.trim();
    if (!this.pageActive || this.loading) return;
    const kind = this.kind;
    if (!publicAddress(link)) {
      this.status = 'Enter a public HTTPS source.';
      return;
    }
    this.episodes = [];
    if (kind === 'audio' || kind === 'video') {
      this.play({ title: this.name.trim() || 'Media', address: link, kind: kind });
      return;
    }
    this.loading = true;
    this.status = '';
    const request = http.createHttp();
    this.active = request;
    try {
      const response = await request.request(link, {
        method: http.RequestMethod.GET,
        header: { 'Accept': kind === 'feed' ? 'application/rss+xml, application/atom+xml, application/xml, text/xml' : 'audio/x-mpegurl, text/plain, */*' },
        expectDataType: http.HttpDataType.STRING,
        connectTimeout: 10000,
        readTimeout: 15000,
        maxLimit: maxFeedBytes,
        usingCache: false
      });
      if (this.active !== request) return;
      if (response.responseCode !== 200 || typeof response.result !== 'string') throw new Error('Feed unavailable');
      if (kind === 'feed') {
        this.episodes = episodesFromRss(response.result);
      } else {
        this.episodes = playlistSources(response.result, link).map((row: PublicSource): Episode => {
          return { title: row.title, address: row.address, kind: row.kind };
        });
      }
      if (this.episodes.length === 0) this.status = 'This source has no supported HTTPS tracks.';
    } catch (_) {
      if (this.active === request) this.status = 'This source could not be opened.';
    } finally {
      if (this.active === request) {
        this.active = undefined;
        this.loading = false;
        request.destroy();
      }
    }
  }

  build() {
    Column({ space: 12 }) {
      Text('Podcasts, playlists and saved media').fontSize(20).fontColor(Color.White).width('100%')
      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach(['feed', 'playlist', 'audio', 'video'], (type: string) => {
          Button((this.kind === type ? '✓ ' : '') + (type === 'feed' ? 'RSS or Atom podcast' :
            type === 'playlist' ? 'M3U playlist' : type === 'audio' ? 'Audio' : 'Video'))
            .enabled(!this.loading).onClick(() => {
              this.kind = type;
              this.episodes = [];
            })
        }, (type: string) => type + this.kind)
      }
      TextInput({ text: this.name, placeholder: 'Name to save on this device' })
        .maxLength(80).onChange((value: string) => this.name = value)
      Row({ space: 8 }) {
        TextInput({ text: this.address, placeholder: 'Public HTTPS address' })
          .layoutWeight(1)
          .onChange((value: string) => this.address = value)
          .onSubmit(() => this.load())
        Button('Open').enabled(!this.loading).onClick(() => this.load())
        Button('Save').enabled(this.ready && !this.writing && !this.loading).onClick(() => this.save())
      }.width('100%')
      if (this.loading) {
        LoadingProgress().width(28).height(28)
      }
      if (this.status) {
        Text(this.status).fontColor(Color.White).width('100%')
      }
      if (this.recording) {
        Row({ space: 8 }) {
          if (!this.waiting) {
            Button('Stop and save').onClick(() => {
              this.stopping = true;
              this.status = 'Saving recording…';
              this.files?.stopRecording();
            })
          }
          Button(this.waiting ? 'Cancel timer' : 'Discard recording').onClick(() => this.discardRecording())
        }.enabled(!this.stopping)
      }
      if (this.downloading) {
        Button('Cancel download').onClick(() => {
          this.downloadId++;
          this.downloading = false;
          this.status = 'Download stopped.';
          this.files?.cancel();
        })
      }
      if (this.offlineReady) {
        Text('Offline copies · 32 MiB per file, 256 MiB total').fontColor(Color.White).width('100%')
        ForEach(this.copies, (copy: OfflineFile) => {
          Row({ space: 6 }) {
            Button('Play ' + copy.title).layoutWeight(1).onClick(() => this.playOffline(copy))
            Button('Delete copy').onClick(() => this.deleteOffline(copy))
          }.width('100%')
        }, (copy: OfflineFile) => copy.key)
      }
      ForEach(this.episodes, (episode: Episode) => {
        Button(this.finished.includes(episode.address) ? '✓ ' + episode.title : episode.title).width('100%')
          .onClick(() => this.play(episode))
      }, (episode: Episode) => episode.address + (this.finished.includes(episode.address) ? ':played' : ':new'))
      if (this.sources.length > 0) {
        Row({ space: 8 }) {
          TextInput({ text: this.query, placeholder: 'Find saved media' })
            .layoutWeight(1).onChange((value: string) => this.query = value)
          Button(this.starred ? 'Show all' : 'Favorites').onClick(() => this.starred = !this.starred)
        }.width('100%')
        if (this.offlineReady && !this.recording && this.sources.some((row: PublicSource): boolean => canRecord(row))) {
          Text('TS or clear HLS · Keep this page open').fontColor(Color.White)
          Row({ space: 8 }) {
            Text('Start in minutes').fontColor(Color.White)
            TextInput({ text: this.delayMinutes }).type(InputType.Number).maxLength(4).layoutWeight(1)
              .onChange((value: string) => this.delayMinutes = value)
            Text('Length in minutes').fontColor(Color.White)
            TextInput({ text: this.clipMinutes }).type(InputType.Number).maxLength(2).layoutWeight(1)
              .onChange((value: string) => this.clipMinutes = value)
          }.width('100%')
        }
        ForEach(this.matches(), (entry: PublicSource) => {
          Row({ space: 6 }) {
            Button(entry.title).layoutWeight(1).onClick(() => this.openSaved(entry))
            if (this.offlineReady && canRecord(entry)) {
              Button('Record').enabled(!this.downloading && !this.recording).onClick(() => this.record(entry))
            } else if (this.offlineReady && extension(entry) !== '') {
              Button('Download').enabled(!this.downloading && !this.recording).onClick(() => this.download(entry))
            }
            Button(entry.favorite ? 'Unfavorite' : 'Favorite').onClick(() => this.favorite(entry))
            Button('Remove').onClick(() => this.commit(
              this.sources.filter((row: PublicSource): boolean => row.address !== entry.address)))
          }.width('100%').enabled(!this.loading && !this.writing)
        }, (entry: PublicSource) => JSON.stringify(entry))
      }
    }.width('100%')
  }
}
