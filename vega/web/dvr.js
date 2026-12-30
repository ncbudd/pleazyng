// SPDX-License-Identifier: GPL-3.0-or-later
// Every change comes from a fresh row belonging to this connection. Keep
// permission checks, storage and start/stop padding on the recording server.
const valid = value => typeof value === "string" && /^[A-Za-z0-9_-]{1,120}$/.test(value);
const size = 40;
function time(value) {
  if (typeof value !== "string" || !Number.isFinite(Date.parse(value))) throw new Error("Invalid airtime");
  return new Date(value).toLocaleString();
}

export function createDvr(request, user, connected) {
  let revision = 0;
  function check(owner) {
    if (!connected() || owner !== revision) throw new Error("Refresh the guide");
  }
  async function load(timers, offset = 0) {
    const owner = ++revision;
    check(owner);
    if (!Number.isSafeInteger(offset) || offset < 0 || offset > 1000000) throw new Error("Invalid guide offset");
    const path = timers ? "/LiveTv/Timers" : "/LiveTv/Programs?UserId=" + user +
      "&HasAired=false&SortBy=StartDate&SortOrder=Ascending&StartIndex=" + offset + "&Limit=" + size;
    const result = await (await request(path)).json();
    check(owner);
    if (!Array.isArray(result.Items)) throw new Error("No guide");
    const page = timers ? result.Items.slice(offset, offset + size) : result.Items.slice(0, size);
    const rows = [];
    for (const item of page) {
      if (!valid(item?.Id) || !valid(item.ChannelId) || typeof item.Name !== "string" ||
          !Number.isFinite(Date.parse(item.StartDate))) continue;
      const label = [item.Name, item.ChannelName, time(item.StartDate)].filter(Boolean).join(" · ");
      const scheduled = !timers && !!(item.TimerId || item.SeriesTimerId);
      const prepare = async () => {
        check(owner);
        if (scheduled) throw new Error("Already scheduled");
        const id = item.Id, channel = item.ChannelId;
        let text, message = "Cancel recording of " + label + "?";
        if (!timers) {
          const plan = await (await request("/LiveTv/Timers/Defaults?ProgramId=" + id)).json();
          check(owner);
          if (plan.ProgramId !== id || plan.ChannelId !== channel ||
              Date.parse(plan.StartDate) !== Date.parse(item.StartDate) ||
              !(Date.parse(plan.EndDate) > Date.parse(plan.StartDate))) throw new Error("Program changed");
          message = "Record " + label + " until " + time(plan.EndDate) + " with server defaults?";
          text = JSON.stringify(plan);
        }
        return {message, async confirm() {
          check(owner);
          ++revision;
          if (timers) await request("/LiveTv/Timers/" + id, "DELETE");
          else await request("/LiveTv/Timers", "POST", text);
        }};
      };
      rows.push({label:scheduled ? "Scheduled · " + label : label, prepare:scheduled ? null : prepare});
    }
    const total = timers ? result.Items.length : result.TotalRecordCount;
    return {rows, more:total == null ? page.length === size : total > offset + size};
  }
  return {load, invalidate() { ++revision; }};
}

export function setupDvr(session) {
  const get = key => document.getElementById("dvr-" + key);
  const panel = get("panel"), list = get("list"), status = get("message");
  const action = get("action"), confirmation = get("confirm");
  let mode, start, rows, pending, version = 0;
  function reset() {
    ++version;
    session()?.dvr?.invalidate();
    panel.hidden = true;
    confirmation.hidden = true;
    pending = null;
    rows = [];
    list.replaceChildren();
    status.textContent = "";
  }
  function update() {
    confirmation.hidden = true;
    pending = null;
    action.disabled = !rows[list.selectedIndex]?.prepare;
    action.textContent = mode ? "Cancel recording" : "Schedule recording";
  }
  async function load(timers, offset = 0, notice = "") {
    reset();
    const owner = version, api = session()?.dvr;
    if (!api) return;
    panel.hidden = false;
    mode = timers;
    start = offset;
    action.disabled = list.disabled = get("prev").disabled = get("next").disabled = true;
    status.textContent = "Loading…";
    try {
      const result = await api.load(timers, offset);
      if (version !== owner) return;
      rows = result.rows;
      rows.forEach((row, i) => list.add(new Option(row.label, String(i))));
      update();
      get("prev").disabled = offset === 0;
      get("next").disabled = !result.more;
      list.disabled = !rows.length;
      status.textContent = notice || (!rows.length ? "No programs on this page." : "");
      if (rows.length) list.focus();
    } catch {
      if (version === owner) status.textContent = "Guide unavailable. Check tuner access and server permissions.";
    }
  }
  get("guide").onclick = () => load(false);
  get("timers").onclick = () => load(true);
  get("close").onclick = reset;
  get("prev").onclick = () => load(mode, start - size);
  get("next").onclick = () => load(mode, start + size);
  list.onchange = () => { ++version; update(); status.textContent = ""; };
  get("back").onclick = list.onchange;
  action.onclick = async () => {
    const owner = ++version;
    action.disabled = true;
    try {
      const plan = await rows[list.selectedIndex].prepare();
      if (owner !== version) return;
      pending = plan;
      status.textContent = plan.message;
      confirmation.hidden = false;
      get("back").focus();
    } catch {
      if (owner === version) status.textContent = "Program unavailable or changed. Refresh the guide.";
    }
  };
  get("apply").onclick = async () => {
    const owner = ++version;
    const plan = pending;
    if (!plan) return;
    pending = null;
    confirmation.hidden = true;
    list.disabled = true;
    status.textContent = "Updating DVR…";
    try {
      await plan.confirm();
      if (version === owner) await load(true, 0, "Server accepted the change. Check scheduled recordings.");
    } catch {
      if (version === owner) status.textContent = "Could not confirm the change. Check scheduled recordings before retrying.";
    }
  };
  return reset;
}
