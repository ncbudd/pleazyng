#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Build a portable comparison from the actual frame-test PNGs."""
import base64
import json
from pathlib import Path

HTML = """<!doctype html>
<html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>Pleazyng · PS5 TV comparisons</title>
<style>
*{box-sizing:border-box}body{margin:0;color:#eef1f5;background:#0b0c10;font:15px system-ui,sans-serif}
main{max-width:1820px;margin:auto;padding:clamp(15px,3vw,42px)}
header,.tools,.meta,nav{display:flex;align-items:center;flex-wrap:wrap;gap:10px 16px}
header{justify-content:space-between;border-bottom:1px solid #343640;padding-bottom:20px}
h1{font-size:clamp(20px,3vw,30px);letter-spacing:-.04em;margin:0 0 4px}
h2{font-size:19px;margin:0}p{color:#b7becb;line-height:1.5;margin:4px 0}
select,button{background:#1d2028;border:1px solid #393e49;border-radius:8px;color:inherit;padding:10px 13px;font:inherit;cursor:pointer}
button[aria-pressed=true]{background:#edf1ff;color:#11131a}
select{max-width:100%}.tools{margin:18px 0 10px;justify-content:space-between}
nav{margin:24px 0 10px}nav select{flex:1;min-width:170px}
.meta{font-variant-numeric:tabular-nums;font-size:14px;color:#c4c9d5}
strong{color:#ffca96}button:focus-visible,select:focus-visible,input:focus-visible{outline:3px solid #86bbff}
#stage{overflow:auto;max-height:75vh;border:1px solid #393d47;background:#040507}
#frames{display:flex;position:relative;min-width:100%;width:100%}
img{display:block;min-width:0;width:100%;height:auto;align-self:flex-start}
.side img{width:50%}#frames:not(.side) #native{position:absolute;inset:0}
#frames img[hidden],label[hidden]{display:none}
#legend{display:flex;justify-content:space-between;gap:10px;color:#c4c9d5;padding:8px 0}
label{display:flex;gap:8px;align-items:center}input{accent-color:#98b2fc}
footer{max-width:870px;margin-top:22px;font-size:14px}
</style>
<main>
<header><div><h1>Pleazyng · PS5 TV comparisons</h1>
<p>Flutter reference images and native PS5 screens rendered with Mesa on a test host</p></div>
<h2 id="summary"></h2></header>
<nav><button id="prev">Previous</button><select id="screen" aria-label="Screen"></select><button id="next">Next</button></nav>
<div class="meta" aria-live="polite" id="metrics"></div>
<div class="tools"><div id="modes">
<button data-mode="side">Side by side</button> <button data-mode="split">Overlay</button>
<button data-mode="delta">Difference</button></div>
<label id="slider">Reveal PS5 <input id="wipe" type="range" min="0" max="100" value="50"></label>
<label><input id="zoom" type="checkbox"> Actual pixels</label></div>
<div id="legend"><span id="left"></span><span id="right"></span></div>
<div id="stage"><div id="frames">
<img id="reference" alt="Flutter TV reference"><img id="native" alt="Native PS5 render"><img id="delta" alt="Absolute RGB difference">
</div></div>
<footer><p>Overlay moves the boundary between the two images. Select Actual pixels to inspect fine details at one image pixel per CSS pixel. Scroll the image to pan.</p>
<p>A pixel counts as changed if any RGBA channel differs. The difference view shows the absolute RGB channel differences, without amplification. Black means identical RGB. The average error measures all three color channels over the whole frame, including the background.</p>
<p>These comparisons cover selected test states. Account data, playback and clocks use fixtures. No console video output was captured.</p></footer>
</main>
<script>
const cases=__FRAMES__;
const get=id=>document.getElementById(id), screenSelect=get('screen'), frames=get('frames');
const modes=Array.from(document.querySelectorAll('[data-mode]'));
let mode='side';
const fmt=n=>n.toLocaleString('en-US');
get('summary').textContent=cases.filter(c=>!c.changed_pixels).length+' of '+cases.length+' exact matches';
cases.forEach((c,i)=>screenSelect.add(new Option((i+1)+' / '+cases.length+'   ·   '+c.title,i)));
function layout(){
  const c=cases[screenSelect.selectedIndex],side=mode==='side',diff=mode==='delta';
  modes.forEach(button=>button.setAttribute('aria-pressed',String(button.dataset.mode===mode)));
  frames.className=mode;
  frames.style.width=get('zoom').checked?c.width*(side?2:1)+'px':'100%';
  frames.style.minWidth=get('zoom').checked?'0':'100%';
  get('reference').hidden=get('native').hidden=diff;
  get('delta').hidden=!diff;
  get('native').style.clipPath=mode==='split'?'inset(0 '+(100-get('wipe').value)+'% 0 0)':'none';
  get('slider').hidden=mode!=='split';
  get('left').textContent=diff?'RGB difference':side?'Flutter TV':'Native PS5';
  get('right').textContent=diff?'':side?'Native PS5':'Flutter TV';
}
function show(n){
  const i=(n+cases.length)%cases.length,c=cases[i];screenSelect.selectedIndex=i;
  for(const id of ['reference','native','delta'])get(id).src='data:image/png;base64,'+c[id];
  get('metrics').textContent=c.width+' × '+c.height+'   ·   '+fmt(c.changed_pixels)+' of '+fmt(c.total_pixels)+
      ' pixels changed   ·   '+(100*c.mean_absolute_rgb_error).toFixed(3)+'% mean RGB error';
  get('stage').scrollTo(0,0);layout();
}
get('prev').onclick=()=>show(screenSelect.selectedIndex-1);
get('next').onclick=()=>show(screenSelect.selectedIndex+1);
screenSelect.onchange=()=>show(screenSelect.selectedIndex);
modes.forEach(button=>button.onclick=()=>{mode=button.dataset.mode;layout()});
get('zoom').onchange=layout;get('wipe').oninput=layout;show(0);
</script></html>"""


def write_review(reference, out, results, destination):
    from PIL import Image

    cases = []
    groups = {"onb": "Sign-in", "liv": "Live TV", "set": "Settings", "mus": "Music", "dl": "Downloads"}
    for name, row in sorted(results.items()):
        if row["outcome"] not in ("equal", "different"):
            raise ValueError(f"Cannot review incomplete comparison for {name}")
        if Path(name).name != name or not name.endswith(".png"):
            raise ValueError("Expected a capture filename")
        group, _, screen = name.removesuffix("-1200.png").split("-", 2)
        title = groups[group] + " · " + screen.replace("-", " ").capitalize()
        with Image.open(out / name) as frame:
            width, height = frame.size
        case = dict(row, title=title, width=width, height=height)
        for key, path in (("reference", reference / name), ("native", out / name), ("delta", out / ("diff-" + name))):
            case[key] = base64.b64encode(path.read_bytes()).decode("ascii")
        cases.append(case)
    if not cases:
        raise ValueError("No frames to review")
    with Path(destination).open("x", encoding="utf-8") as file:
        file.write(HTML.replace("__FRAMES__", json.dumps(cases).replace("<", "\\u003c")))
