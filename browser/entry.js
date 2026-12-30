// SPDX-License-Identifier: GPL-3.0-or-later
import { captions } from "./captions.js";
import { setupReader } from "./reader.js";
import { openFiles } from "../vega/web/offline.js";
import "../vega/web/player.js";

const main = document.querySelector("main");
const workspace = document.createElement("div");
workspace.id = "workspace";
const library = document.createElement("aside");
const picture = document.createElement("section");
picture.id = "picture";
const screen = document.querySelector("#screen");
screen.classList.add("empty");
const video = document.querySelector("video");
video.addEventListener("loadstart", () => screen.classList.remove("empty"));
video.addEventListener("emptied", () => screen.classList.toggle("empty", !video.hasAttribute("src")));
const controls = document.querySelector("nav");
const fullscreen = document.createElement("button");
fullscreen.textContent = "Full screen";
fullscreen.onclick = () => screen.requestFullscreen().catch(() => {
  document.querySelector("#status").textContent = "Full screen unavailable.";
});
if (document.fullscreenEnabled) controls.insertBefore(fullscreen, controls.children[1]);
const title = (tag, text) => {
  const element = document.createElement(tag);
  element.textContent = text;
  return element;
};
const brand = document.createElement("header");
brand.append(title("strong", "Pleazyng"), title("span", "Space to pause   ·   ←  → to seek   ·   F for full screen"));
picture.append(title("h1","Player"), screen, controls, document.querySelector("#detail-help").parentElement);
library.append(title("h2","Sources"), ...Array.from(main.children));
for (const button of library.querySelectorAll("[data-provider]")) button.textContent = button.dataset.provider;
controls.querySelector("#strength").setAttribute("aria-label","Video processing");
captions(library, video, screen);
setupReader(library, video, true, openFiles);
workspace.append(picture, library);
main.append(brand, workspace);
window.addEventListener("keydown", event => {
  if (!video.hasAttribute("src") || event.altKey || event.metaKey || event.ctrlKey ||
      event.target.closest("input,select,textarea,button,summary,video")) return;
  if (event.code === "Space") document.querySelector("#toggle").click();
  else if (event.key === "ArrowLeft" || event.key === "ArrowRight")
    video.currentTime = Math.max(0, video.currentTime + (event.key === "ArrowLeft" ? -10 : 10));
  else if (event.code === "KeyF" && document.fullscreenEnabled) {
    if (document.fullscreenElement) document.exitFullscreen();
    else fullscreen.click();
  } else return;
  event.preventDefault();
});

if ("serviceWorker" in navigator && window.isSecureContext)
  navigator.serviceWorker.register("./worker.js").catch(() => {
    document.querySelector("#offline-status").textContent = "This browser cannot keep the player available offline.";
  });
