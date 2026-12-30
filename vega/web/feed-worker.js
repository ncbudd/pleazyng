// SPDX-License-Identifier: GPL-3.0-or-later
// Service workers have no DOMParser. Only inspect the first RSS item.
import sax from "sax";
import { episode } from "./podcasts.js";

export function workerEpisode(feed, body) {
  if (/<!\s*(doctype|entity)/i.test(body)) return null;
  const parser = sax.parser(true, {strictEntities:true});
  const path = [];
  let first = false, closed = false, title = "", file;
  const item = "rss/channel/item";
  parser.onopentag = tag => {
    if (path.length === 64) throw new Error("Excessive XML depth");
    path.push(tag.name);
    if (closed) return;
    const at = path.join("/");
    if (at === item) first = true;
    if (at === item+"/enclosure" && !file) file = tag.attributes;
  };
  parser.onclosetag = () => {
    if (first && path.length === 3) closed = true;
    path.pop();
  };
  parser.ontext = parser.oncdata = text => {
    if (!closed && path.join("/") === item+"/title") title = (title+text).slice(0,100);
  };
  try { parser.write(body).close(); }
  catch { return null; }
  return file && closed ? episode(feed, {...file, name:title.trim()}) : null;
}
