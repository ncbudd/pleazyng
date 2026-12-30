// SPDX-License-Identifier: GPL-3.0-or-later
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { stripTypeScriptTypes } from "node:module";
import test from "node:test";

// Supply the device XML converter's node tree, exercising the same filters
// and saved-address policy as the native podcast browser.
const read = name => readFileSync(new URL("../entry/src/main/ets/pages/" + name + ".ets", import.meta.url), "utf8");
const raw = read("PodcastBrowser");
const source = read("SavedSources") + "\n" + raw.slice(raw.indexOf("interface RssNode"), raw.indexOf("@Component"));
const adapter = "const convertxml = {ConvertXML: class {convertToJSObject(body){return JSON.parse(body)}}};\n";
const {episodesFromRss} = await import("data:text/javascript;base64," +
    Buffer.from(adapter + stripTypeScriptTypes(source) + "\nexport {episodesFromRss};").toString("base64"));

test("Atom enclosures use the HTTPS audio policy and skip alternates and duplicates", () => {
  const address = "https://media.example/test.mp3";
  const entry = {_name:"entry", _elements:[
    {_name:"title", _elements:[{_text:"Show"}, {_cdata:" one"}]},
    ...[{rel:"alternate",href:address}, {rel:"enclosure",href:"http://media.example/unsafe.mp3"},
      {rel:"enclosure",href:address}].map(link => ({_name:"link",_attributes:{...link,type:"audio/mpeg"}}))
  ]};
  const feed = JSON.stringify({_elements:[{_name:"feed",_elements:[entry,entry]}]});
  assert.deepEqual(episodesFromRss(feed), [{title:"Show one",address,kind:"audio"}]);
  assert.throws(() => episodesFromRss("<!DOCTYPE rss>"));
});

test("RSS audio enclosures remain available", () => {
  const url = "https://media.example/test.m4a";
  const item = {_name:"item",_elements:[{_name:"enclosure",_attributes:{url,type:"audio/mp4"}}]};
  const channel = {_name:"channel",_elements:[item]};
  const xml = JSON.stringify({_elements:[{_name:"rss",_elements:[channel]}]});
  assert.equal(episodesFromRss(xml)[0].address,url);
});
