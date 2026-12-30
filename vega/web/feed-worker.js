// SPDX-License-Identifier: GPL-3.0-or-later
// Service workers have no DOMParser. Only inspect the first RSS item or Atom entry.
import sax from "sax";
import { episode } from "./podcasts.js";

export function workerEpisode(feed, body) {
  if (/<!\s*(doctype|entity)/i.test(body)) return null;
  const parser = sax.parser(true, {strictEntities:true});
  const path = [];
  let first = false, closed = false, title = "", file;
  let item = "rss/channel/item", atom = false;
  parser.onopentag = tag => {
    if (path.length === 64) throw new Error("Excessive XML depth");
    path.push(tag.name);
    if (closed) return;
    if (path.length === 1 && tag.name === "feed") {
      atom = true;
      item = "feed/entry";
    }
    const at = path.join("/");
    if (at === item) first = true;
    if (!file && !atom && at === item+"/enclosure") file = tag.attributes;
    if (!file && atom && at === item+"/link" && tag.attributes.rel === "enclosure")
      file = {...tag.attributes, url:tag.attributes.href};
  };
  parser.onclosetag = () => {
    if (first && path.length === (atom ? 2 : 3)) closed = true;
    path.pop();
  };
  parser.ontext = parser.oncdata = text => {
    if (!closed && path.join("/") === item+"/title") title = (title+text).slice(0,100);
  };
  try { parser.write(body).close(); }
  catch { return null; }
  return file && closed ? episode(feed, {...file, name:title.trim()}) : null;
}
