// SPDX-License-Identifier: GPL-3.0-or-later
export function streamAddress(value) {
  const url = new URL(value);
  if (url.protocol !== "https:" || url.username || url.password || url.hash) throw new Error("Invalid stream");
  return url.href;
}

export function setupPanes(main, browser) {
  const get = key => document.getElementById("panes-" + key);
  const screen = document.getElementById("screen");
  const panes = [main], names = ["Main video"];
  const list = get("list");
  let audible = main, muted = false;
  function selectAudio(next) {
    audible = next;
    for (const player of panes) player.muted = player !== next;
  }
  function update() {
    list.replaceChildren();
    panes.forEach((player, index) => {
      list.add(new Option((index+1) + " · " + names[index] + (player === audible ? " · Audio" : ""), index));
    });
    list.selectedIndex = panes.indexOf(audible);
    screen.classList.toggle("grid", panes.length > 1);
    get("add").disabled = get("file").disabled = panes.length >= 4;
    get("clear").disabled = panes.length === 1;
    get("remove").disabled = list.selectedIndex <= 0;
  }
  function remove(player) {
    const i = panes.indexOf(player);
    if (i < 1) return;
    player.onended = player.onerror = null;
    player.pause();
    if (player.src.startsWith("blob:")) URL.revokeObjectURL(player.src);
    player.removeAttribute("src");
    player.load();
    player.remove();
    panes.splice(i,1);
    names.splice(i,1);
    if (audible === player) selectAudio(main);
    if (panes.length === 1) main.muted = muted;
    update();
  }
  function clear() {
    for (const player of panes.slice(1)) remove(player);
    get("status").textContent = "";
  }
  function add(source, name) {
    if (!main.currentSrc || main.readyState < 1 || panes.length >= 4) {
      get("status").textContent = "Play the main video first. Multiview supports up to four videos.";
      return;
    }
    if (panes.length === 1) muted = main.muted;
    const player = document.createElement("video");
    player.playsInline = true;
    player.muted = true;
    player.setAttribute("aria-label",name);
    player.src = typeof source === "string" ? source : URL.createObjectURL(source);
    function fail() {
      if (!panes.includes(player)) return;
      remove(player);
      get("status").textContent = "Could not play this stream. Check its format or close another video.";
    }
    player.onerror = fail;
    player.onended = () => remove(player);
    panes.push(player);
    names.push(name);
    screen.append(player);
    get("status").textContent = "";
    update();
    player.play().catch(fail);
  }
  get("form").onsubmit = event => {
    event.preventDefault();
    const url = get("url");
    try {
      const source = streamAddress(url.value);
      add(source, new URL(source).hostname);
    } catch { get("status").textContent = "Enter an HTTPS video address without login details."; }
    url.value = "";
  };
  get("local").hidden = !browser;
  get("file").onchange = event => {
    const input = event.target;
    if (input.files[0]) add(input.files[0],"Local video");
    input.value = "";
  };
  list.onchange = () => { get("remove").disabled = list.selectedIndex <= 0; };
  get("audio").onclick = () => {
    const player = panes[list.selectedIndex];
    if (player) { selectAudio(player); update(); }
  };
  get("remove").onclick = () => remove(panes[list.selectedIndex]);
  get("clear").onclick = clear;
  main.addEventListener("volumechange", () => {
    if (panes.length > 1 && !main.muted && audible !== main) { selectAudio(main); update(); }
  });
  for (const event of ["emptied","ended","error"]) main.addEventListener(event, clear);
  window.addEventListener("pagehide",clear);
  update();
}
