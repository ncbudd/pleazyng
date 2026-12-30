// SPDX-License-Identifier: GPL-3.0-or-later
import { fileControl } from "./remote-file.js";
// Open only the requested entry. No extraction to the filesystem, embedded
// markup, remote images, scripts, encrypted entries or ZIP64 support.
const MiB = 1024 * 1024;
const decoder = new TextDecoder("utf-8", {fatal:true});
const check = ok => { if (!ok) throw new Error("Unsupported book"); };
const crc = Uint32Array.from({length:256}, (_, n) => {
  for (let i=0; i<8; ++i) n = (n >>> 1) ^ ((n & 1) ? 0xedb88320 : 0);
  return n;
});

async function bytes(file, offset, size) {
  check(offset >= 0 && size >= 0 && offset + size <= file.size);
  return new DataView(await file.slice(offset, offset+size).arrayBuffer());
}

async function archive(file) {
  const count = Math.min(65557,file.size);
  const tail = await bytes(file,file.size-count,count);
  let i = count - 22;
  while (i >= 0 && (tail.getUint32(i,true) !== 0x06054b50 || i + 22 + tail.getUint16(i+20,true) !== count)) i--;
  check(i >= 0 && tail.getUint32(i+4,true) === 0);
  const total = tail.getUint16(i+10,true);
  const size = tail.getUint32(i+12,true), start = tail.getUint32(i+16,true);
  check(total > 0 && total <= 5000 && total === tail.getUint16(i+8,true) &&
    size <= 4*MiB && start + size === file.size-count+i);
  const directory = await bytes(file,start,size);
  const files = new Map();
  for (let index=0, p=0; index<total; index++) {
    const u16 = at => directory.getUint16(p+at,true);
    const u32 = at => directory.getUint32(p+at,true);
    check(p+46 <= size && u32(0) === 0x02014b50 && !(u16(8)&1) && !u16(34));
    const length = u16(28), next = p + 46 + length + u16(30) + u16(32);
    check(next <= size && length > 0 && length <= 2048);
    const name = decoder.decode(new Uint8Array(directory.buffer,p+46,length));
    check(!files.has(name) && !/[\x00\\]|(^|\/)\.\.(\/|$)/.test(name));
    files.set(name,{method:u16(10),crc:u32(16),packed:u32(20),size:u32(24),offset:u32(42)});
    p = next;
  }
  async function read(name, cap) {
    const entry = files.get(name);
    check(entry && entry.size > 0 && entry.size <= cap && entry.packed <= cap+65536);
    const header = await bytes(file,entry.offset,30);
    const u16 = at => header.getUint16(at,true);
    check(header.getUint32(0,true) === 0x04034b50 && !(u16(6)&1) && u16(8) === entry.method);
    const offset = entry.offset+30+u16(26)+u16(28);
    check(offset + entry.packed <= start && (entry.method === 0 || entry.method === 8));
    let stream = file.slice(offset,offset+entry.packed).stream();
    if (entry.method === 8) stream = stream.pipeThrough(new DecompressionStream("deflate-raw"));
    const reader = stream.getReader();
    const data = new Uint8Array(entry.size);
    let pos = 0, sum = -1;
    try {
      for (;;) {
        const {done,value} = await reader.read();
        if (done) break;
        check(pos+value.length <= data.length);
        data.set(value,pos);
        pos += value.length;
        for (const n of value) sum = (sum >>> 8) ^ crc[(sum ^ n)&255];
      }
    } finally { await reader.cancel().catch(() => {}); }
    check(pos === data.length && ((~sum)>>>0) === entry.crc);
    return data;
  }
  return {files,read};
}

function textBook(text) {
  const pages = [];
  for (let i=0; i<text.length;) {
    let end = Math.min(i+2400,text.length);
    if (end < text.length) {
      const split = Math.max(text.lastIndexOf("\n",end-1),text.lastIndexOf(" ",end-1));
      if (split > i+1600) end = split+1;
      if (/[\ud800-\udbff]/.test(text[end-1])) end--;
    }
    pages.push(text.slice(i,end));
    i = end;
  }
  check(pages.length);
  return {length:pages.length, page:async n => pages[n]};
}

async function epub(zip) {
  async function xml(path) {
    const text = decoder.decode(await zip.read(path,2*MiB));
    check(!/<!ENTITY|<!DOCTYPE[^>]*\[/i.test(text));
    const doc = new DOMParser().parseFromString(text,"application/xml");
    check(!doc.querySelector("parsererror"));
    return doc;
  }
  const container = await xml("META-INF/container.xml");
  const opf = container.querySelector("rootfile")?.getAttribute("full-path");
  const pkg = await xml(opf);
  const manifest = new Map();
  for (const item of pkg.querySelectorAll("manifest > item")) {
    const href = item.getAttribute("href");
    if (!href || !["application/xhtml+xml","text/html"].includes(item.getAttribute("media-type"))) continue;
    const base = new URL("https://book.invalid/");
    base.pathname = opf;
    const url = new URL(href, base);
    check(url.origin === base.origin);
    manifest.set(item.id,decodeURIComponent(url.pathname.slice(1)));
  }
  const spine = Array.from(pkg.querySelectorAll("spine > itemref"), node => manifest.get(node.getAttribute("idref"))).filter(Boolean);
  check(spine.length && spine.length <= 3000);
  return {length:spine.length, async page(n) {
    const chapter = await xml(spine[n]);
    const body = chapter.querySelector("body");
    check(body);
    for (const item of body.querySelectorAll("script,style,svg,iframe,object")) item.remove();
    for (const item of body.querySelectorAll("p,h1,h2,h3,h4,br,li,blockquote")) item.append("\n");
    return body.textContent.trim() || "This chapter has no readable text.";
  }};
}

export async function openBook(file) {
  check(file.size > 0 && file.size <= 512*MiB);
  if (/\.txt$/i.test(file.name)) {
    check(file.size <= 8*MiB);
    return textBook(decoder.decode(await file.arrayBuffer()));
  }
  check(/\.(cbz|epub)$/i.test(file.name));
  const zip = await archive(file);
  if (/\.epub$/i.test(file.name)) return epub(zip);
  const names = [...zip.files.keys()].filter(n => /\.(png|jpe?g|webp)$/i.test(n) && !n.startsWith("__MACOSX/"))
    .sort((a,b) => a.localeCompare(b,"en",{numeric:true}));
  check(names.length);
  return {length:names.length, async page(n) {
    const data = await zip.read(names[n],16*MiB);
    const mime = /\.png$/i.test(names[n]) ? "png" : /\.webp$/i.test(names[n]) ? "webp" : "jpeg";
    const bitmap = await createImageBitmap(new Blob([data],{type:"image/"+mime}));
    try {
      check(bitmap.width*bitmap.height <= 24000000);
      const canvas = document.createElement("canvas");
      canvas.width = bitmap.width;
      canvas.height = bitmap.height;
      canvas.getContext("2d").drawImage(bitmap,0,0);
      return canvas;
    } finally { bitmap.close(); }
  }};
}

async function fingerprint(file) {
  const parts = new Blob([String(file.size),file.slice(0,65536),file.slice(-65536)]);
  const id = new Uint8Array(await crypto.subtle.digest("SHA-256",await parts.arrayBuffer()));
  return Array.from(id, v => v.toString(16).padStart(2,"0")).join("");
}

export function setupReader(parent, video, local, openFiles) {
  const block = document.createElement("details");
  block.innerHTML = '<summary>Read on this device</summary><label>Text, EPUB or CBZ<input type="file" accept=".txt,.epub,.cbz" id="book-file"></label>' +
    '<small>EPUB chapters open as text. Reopen the same file to resume. HTTPS books up to 64 MiB.</small><div role="status"></div>';
  parent.append(block);
  const panel = document.createElement("dialog");
  panel.id = "reader";
  panel.innerHTML = '<nav><button>Previous</button><span></span><button>Next</button><button>Close</button></nav><article tabindex="0"></article>';
  document.body.append(panel);
  const [back, next, close] = panel.querySelectorAll("button");
  const display = panel.querySelector("article"), label = panel.querySelector("span");
  const input = block.querySelector("input"), status = block.querySelector("[role=status]");
  const key = "pleazyng.reading.v1";
  let book, id, page = 0, version = 0;
  function history() {
    try {
      const data = JSON.parse(localStorage.getItem(key));
      if (Array.isArray(data)) return data.filter(x => typeof x?.id === "string" && Number.isInteger(x.page));
    } catch {}
    return [];
  }
  async function show(n) {
    if (!book || n < 0 || n >= book.length) return;
    const owner = ++version;
    back.disabled = next.disabled = true;
    try {
      const content = await book.page(n);
      if (owner !== version) return;
      page = n;
      display.replaceChildren(content);
      display.scrollTop = 0;
      label.textContent = (page+1) + " / " + book.length;
      try { localStorage.setItem(key, JSON.stringify([{id,page},...history().filter(x => x.id !== id)].slice(0,100))); }
      catch { label.textContent += " · Position unsaved"; }
    } catch {
      if (owner !== version) return;
      page = n;
      display.textContent = "This page could not be opened.";
      label.textContent = (page+1) + " / " + book.length;
    }
    back.disabled = !page;
    next.disabled = page+1 >= book.length;
  }
  back.onclick = () => show(page-1);
  next.onclick = () => show(page+1);
  close.onclick = () => panel.close();
  panel.onclose = () => { version++; book = null; display.replaceChildren(); };
  panel.onkeydown = event => {
    event.stopPropagation();
    if (event.key === "ArrowLeft") back.click();
    if (event.key === "ArrowRight") next.click();
  };
  const shelf = document.createElement("div");
  shelf.hidden = true;
  shelf.innerHTML = '<label>Keep the next book offline as <input maxlength="100" id="book-name" placeholder="Leave blank to open once"></label>' +
    '<small>Saved books share download storage. Up to 64 MiB each, 32 files and 256 MiB total.</small>' +
    '<div class="actions"><select aria-label="Offline books" id="book-shelf"></select>' +
    '<button id="book-read">Read offline</button><button id="book-delete">Delete book</button></div>';
  const list = shelf.querySelector("select"), name = shelf.querySelector("input");
  const [read, remove] = shelf.querySelectorAll("button");
  block.querySelector("summary").after(shelf);
  let db, copies = [];
  async function refresh() {
    copies = (await db.list()).filter(row => ["cbz","epub","txt"].includes(row.book));
    list.replaceChildren(...copies.map(row => new Option(row.name, row.id)));
    read.disabled = remove.disabled = list.disabled = !copies.length;
  }
  openFiles().then(async storage => {
    db = storage;
    await refresh();
    shelf.hidden = false;
  }).catch(() => { status.textContent = "Offline storage unavailable. You can still read books."; });
  read.onclick = () => {
    const copy = copies[list.selectedIndex];
    if (copy && !input.disabled) {
      cancel();
      open(new File([copy.blob], "offline." + copy.book), true);
    }
  };
  remove.onclick = async () => {
    const copy = copies[list.selectedIndex];
    if (!copy) return;
    remove.disabled = true;
    try {
      await db.remove(copy.id);
      await refresh();
      status.textContent = "Offline book removed.";
    } catch {
      remove.disabled = false;
      status.textContent = "Could not remove this copy.";
    }
  };
  const cancel = fileControl(block, input, status, "book", local, file => open(file, false));
  async function open(file, offline) {
    status.textContent = "Opening…";
    input.disabled = true;
    try {
      book = await openBook(file);
      id = await fingerprint(file);
      const saved = history().find(x => x.id === id)?.page ?? 0;
      let message = "";
      const title = name.value.trim();
      if (!offline && title && db) {
        try {
          check(!/https?:\/\/|[\x00-\x1f]/i.test(title));
          const extension = file.name.split(".").pop().toLowerCase();
          const savedId = await db.save(title, file.slice(), extension);
          await refresh();
          list.value = String(savedId);
          message = "Saved for offline reading.";
        } catch { message = "Opened once. Check the book name, file size and available storage."; }
        name.value = "";
      }
      video.pause();
      panel.showModal();
      status.textContent = message;
      await show(Math.max(0,Math.min(saved,book.length-1)));
    } catch { book = null; status.textContent = "Try a UTF-8 text file, a text EPUB or an unencrypted CBZ."; }
    finally { input.disabled = false; }
  }
}
