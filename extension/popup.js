// Toolbar popup: lists tabs and discards them directly, with no Mac app needed.
// Works in Chrome, Edge and other Chromium browsers on Windows, macOS and Linux.

const $ = (s) => document.querySelector(s);
const SVG = "http://www.w3.org/2000/svg";
let tabs = [];
let currentWindowId = null;
const sleeping = new Set(); // optimistic: shown asleep before Chrome confirms

function hostOf(url) {
  try { return new URL(url).hostname.replace(/^www\./, "") || url; } catch { return url || "—"; }
}

function favicon(url) {
  const u = new URL(chrome.runtime.getURL("/_favicon/"));
  u.searchParams.set("pageUrl", url);
  u.searchParams.set("size", "32");
  return u.toString();
}

function icon(kind) {
  const svg = document.createElementNS(SVG, "svg");
  svg.setAttribute("viewBox", "0 0 24 24");
  if (kind === "moon") {
    svg.classList.add("moon");
    const use = document.createElementNS(SVG, "use");
    use.setAttribute("href", "#moon");
    svg.appendChild(use);
  } else {
    svg.classList.add("arrow");
    const p = document.createElementNS(SVG, "path");
    p.setAttribute("d", "M7 17L17 7M9 7h8v8");
    svg.appendChild(p);
  }
  return svg;
}

function el(tag, cls, text) {
  const e = document.createElement(tag);
  if (cls) e.className = cls;
  if (text !== undefined) e.textContent = text; // page titles are untrusted: always textContent
  return e;
}

const isAsleep = (t) => t.discarded || sleeping.has(t.id);
const canDiscard = (t) => !t.active && !isAsleep(t);

async function load() {
  const [all, win] = await Promise.all([chrome.tabs.query({}), chrome.windows.getCurrent()]);
  const self = chrome.runtime.getURL("");
  tabs = all.filter((t) => !(t.url || "").startsWith(self)); // never list our own page
  currentWindowId = win.id;
  for (const id of [...sleeping]) {
    const t = tabs.find((x) => x.id === id);
    if (!t || t.discarded) sleeping.delete(id);
  }
  render();
}

function render() {
  const asleep = tabs.filter(isAsleep).length;
  const windows = new Set(tabs.map((t) => t.windowId)).size;
  $("#stats").textContent =
    `${tabs.length - asleep} in memory · ${asleep} asleep · ${windows} window${windows === 1 ? "" : "s"}`;
  $("#discardAll").disabled = !tabs.some(canDiscard);

  const q = $("#search").value.trim().toLowerCase();
  const shown = q ? tabs.filter((t) => (t.title || "").toLowerCase().includes(q) || (t.url || "").toLowerCase().includes(q)) : tabs;

  // This window first, then the others in order.
  const ids = [...new Set(shown.map((t) => t.windowId))].sort((a, b) => (a === currentWindowId ? -1 : b === currentWindowId ? 1 : a - b));
  const list = $("#list");
  const scroll = list.scrollTop;
  list.replaceChildren();

  ids.forEach((wid, n) => {
    const wtabs = shown.filter((t) => t.windowId === wid).sort((a, b) => a.index - b.index);
    if (ids.length > 1) {
      const h = el("div", "section", `${wid === currentWindowId ? "THIS WINDOW" : "WINDOW " + (n + 1)} · ${wtabs.length} TABS`);
      const b = el("button", "", "Discard window");
      b.disabled = !wtabs.some(canDiscard);
      b.onclick = () => discard(wtabs);
      h.appendChild(b);
      list.appendChild(h);
    }
    for (const t of wtabs) list.appendChild(row(t));
  });
  list.scrollTop = scroll;

  const empty = $("#empty");
  empty.hidden = shown.length > 0;
  if (!shown.length) {
    empty.replaceChildren(el("b", "", q ? "No matches" : "No tabs open"),
      document.createTextNode(q ? `No tab matches “${$("#search").value}”.` : "Open some tabs first."));
  }
}

function row(t) {
  const r = el("div", "row");
  if (t.active) r.classList.add("is-active");
  if (isAsleep(t)) r.classList.add("asleep");
  r.title = t.url || "";

  const tile = el("div", "itile");
  const img = el("img");
  img.src = favicon(t.url || "");
  img.alt = "";
  tile.appendChild(img);
  if (isAsleep(t)) {
    const badge = el("div", "badge");
    badge.appendChild(icon("moon"));
    tile.appendChild(badge);
  }

  const txt = el("div", "txt");
  txt.append(el("div", "ti", t.title || t.url || "Untitled"),
             el("div", "ho", (t.pinned ? "📌 " : "") + (t.audible ? "🔊 " : "") + hostOf(t.url)));

  r.append(tile, txt);
  if (t.active) r.appendChild(el("span", "pill active", "ACTIVE"));
  else if (isAsleep(t)) r.appendChild(el("span", "pill asleep", "ASLEEP"));

  if (!t.active) {
    const acts = el("div", "acts");
    const go = el("button", "ib");
    go.title = "Switch to this tab";
    go.appendChild(icon("arrow"));
    go.onclick = (e) => { e.stopPropagation(); focus(t); };
    acts.appendChild(go);
    if (!isAsleep(t)) {
      const zz = el("button", "ib");
      zz.title = "Discard (free its memory)";
      zz.appendChild(icon("moon"));
      zz.onclick = (e) => { e.stopPropagation(); discard([t]); };
      acts.appendChild(zz);
    }
    r.appendChild(acts);
  }

  r.onclick = () => (t.active || isAsleep(t) ? focus(t) : discard([t]));
  return r;
}

async function discard(list) {
  const targets = list.filter(canDiscard);
  if (!targets.length) return;
  targets.forEach((t) => sleeping.add(t.id));
  render();
  await Promise.all(targets.map((t) => chrome.tabs.discard(t.id).catch(() => sleeping.delete(t.id))));
  setTimeout(load, 300);
}

async function focus(t) {
  await chrome.tabs.update(t.id, { active: true });
  await chrome.windows.update(t.windowId, { focused: true });
  window.close();
}

$("#discardAll").onclick = () => discard(tabs);
$("#search").addEventListener("input", render);

// Keep the list live while the popup is open.
let timer;
const refresh = () => { clearTimeout(timer); timer = setTimeout(load, 150); };
for (const ev of [chrome.tabs.onCreated, chrome.tabs.onRemoved, chrome.tabs.onActivated, chrome.tabs.onMoved,
                  chrome.tabs.onAttached, chrome.tabs.onDetached, chrome.tabs.onReplaced, chrome.tabs.onUpdated]) {
  ev.addListener(refresh);
}

load();
