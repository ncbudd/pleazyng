// SPDX-License-Identifier: GPL-3.0-or-later

// Foreground clips share the offline library. Keep room for the remuxed
// copy and never retain an authenticated address or an incomplete DB entry.
const packet = 188;
const limit = Math.floor(32 * 1024 * 1024 / packet) * packet;
export async function capture(item, control, progress) {
  const url = new URL(item.url);
  if (item.kind !== "media" || url.protocol !== "https:" || url.username || url.password ||
      url.search || url.hash || !/\.ts$/i.test(url.pathname)) throw new Error("Select a public TS stream");
  const signal = control.signal;
  const response = await fetch(url.href, {signal, credentials:"omit", referrerPolicy:"no-referrer",
    redirect:"error", cache:"no-store"});
  const reader = response.body?.getReader();
  if (!reader) throw new Error("Missing stream");
  const parts = [];
  let size = 0;
  try {
    if (response.status !== 200) throw new Error("Unavailable");
    while (size < limit && !signal.aborted) {
      const {value,done} = await reader.read();
      if (done) {
        const declared = Number(response.headers.get("content-length"));
        if ((declared && size !== declared) || size % packet) throw new Error("Interrupted capture");
        break;
      }
      const block = value.subarray(0, limit-size);
      for (let i = (packet - size % packet) % packet; i < block.length; i += packet)
        if (block[i] !== 0x47) throw new Error("Invalid TS sync");
      size += block.length;
      parts.push(new Blob([block]));
      progress(size);
    }
  } catch (error) {
    if (!signal.aborted || signal.reason !== "save") throw error;
  } finally {
    await reader.cancel().catch(() => {});
  }
  if (signal.aborted && signal.reason !== "save") throw new Error("Discarded");
  if (size < packet * 10) throw new Error("Empty recording");
  return new Blob(parts).slice(0, size - size % packet, "video/mp2t");
}
