// SPDX-License-Identifier: GPL-3.0-or-later
// Fetch without account headers or cookies. Only the reader can save an explicit offline copy.
export async function remoteFile(value, kind, signal) {
  const url = new URL(value);
  const extension = /\.([a-z0-9]+)$/i.exec(url.pathname)?.[1]?.toLowerCase();
  const sizes = kind === "caption" ? {srt:2, vtt:2, ass:2, ssa:2} : {txt:8, epub:64, cbz:64};
  if (url.protocol !== "https:" || url.username || url.password || url.hash ||
      !Object.hasOwn(sizes, extension) ||
      url.href.length > 2048) throw Error("Invalid file address");
  const cap = sizes[extension] * 1024 * 1024;
  const response = await fetch(url.href, {
    credentials:"omit", referrerPolicy:"no-referrer", cache:"no-store", redirect:"error", signal,
  });
  if (!response.body) throw Error("Missing response");
  const reader = response.body.getReader();
  const chunks = [];
  let size = 0, complete = false;
  try {
    if (response.status !== 200 || Number(response.headers.get("content-length")) > cap)
      throw Error("Not a complete, supported file");
    for (;;) {
      const result = await reader.read();
      if (result.done) break;
      size += result.value.byteLength;
      if (size > cap) throw Error("File too large");
      chunks.push(result.value);
    }
    const declared = Number(response.headers.get("content-length"));
    if (!size || (declared && response.headers.get("content-encoding") === "identity" && declared !== size))
      throw Error("Empty or incomplete file");
    signal?.throwIfAborted();
    complete = true;
    return new File(chunks, "remote." + extension);
  } finally {
    if (!complete) await reader.cancel().catch(() => {});
    reader.releaseLock();
  }
}

export function fileControl(box, input, status, kind, local, open) {
  const form = document.createElement("form");
  form.autocomplete = "off";
  const address = document.createElement("input");
  address.type = "url";
  address.required = true;
  address.id = kind + "-url";
  address.placeholder = kind === "caption" ? "HTTPS SRT, VTT, SSA or ASS" : "HTTPS text, EPUB or CBZ";
  address.setAttribute("aria-label", address.placeholder);
  const button = document.createElement("button");
  const label = kind === "caption" ? "Load subtitles" : "Open book";
  button.textContent = label;
  form.append(address, button);
  input.parentElement.hidden = !local;
  input.parentElement.after(form);
  let pending;
  function end() {
    if (!pending) return;
    pending.abort();
    pending = null;
    button.textContent = label;
    address.disabled = false;
    status.textContent = "";
  }
  button.onclick = event => {
    if (pending) { event.preventDefault(); end(); }
  };
  input.onchange = () => {
    const file = input.files[0];
    input.value = "";
    if (!file) return;
    end();
    open(file);
  };
  form.onsubmit = async event => {
    event.preventDefault();
    if (pending || input.disabled) return;
    const task = pending = new AbortController();
    const value = address.value;
    address.value = "";
    address.disabled = true;
    button.textContent = "Cancel";
    status.textContent = "Loading…";
    const timeout = setTimeout(() => task.abort(), 45000);
    try {
      const file = await remoteFile(value, kind, task.signal);
      if (pending !== task) return;
      end();
      await open(file);
    } catch {
      if (pending === task) {
        end();
        status.textContent = "Check the file type, size and HTTPS sharing permissions.";
      }
    } finally { clearTimeout(timeout); }
  };
  window.addEventListener("pagehide", end);
  return end;
}
