// Bridge between Chrome and the Tab Discarder menu bar app.
// The app runs a WebSocket server on 127.0.0.1; this worker connects to it,
// pushes the tab list whenever it changes, and discards tabs on request.

const PORT = 47821;
const TOKEN = "__TOKEN__";
// Edge (and other Chromium browsers) run this same extension; tell the app which one we are.
const BROWSER = navigator.userAgent.includes("Edg/") ? "Edge" : "Chrome";
// The menu bar app only exists on macOS; elsewhere the toolbar popup works on its own.
const IS_MAC = navigator.userAgent.includes("Mac OS X");

let ws = null;
let pingTimer = null;
let sendTimer = null;

function connect() {
  if (!IS_MAC) return;
  if (ws && (ws.readyState === WebSocket.CONNECTING || ws.readyState === WebSocket.OPEN)) return;
  try {
    ws = new WebSocket(`ws://127.0.0.1:${PORT}`);
  } catch (e) {
    ws = null;
    return;
  }
  ws.onopen = () => {
    ws.send(JSON.stringify({ type: "hello", token: TOKEN, browser: BROWSER }));
    sentIcons.clear(); // the app may have restarted and lost its icon cache
    sendTabs();
    // Traffic every 20 s keeps the MV3 service worker alive while the app is running.
    clearInterval(pingTimer);
    pingTimer = setInterval(() => {
      if (ws && ws.readyState === WebSocket.OPEN) ws.send('{"type":"ping"}');
    }, 20000);
  };
  ws.onmessage = (e) => handle(e.data);
  ws.onclose = () => {
    clearInterval(pingTimer);
    ws = null;
  };
  ws.onerror = () => {}; // onclose follows
}

async function handle(raw) {
  let msg;
  try { msg = JSON.parse(raw); } catch { return; }
  if (msg.type === "discard" && Array.isArray(msg.ids)) {
    for (const id of msg.ids) {
      try { await chrome.tabs.discard(id); } catch { /* active or already gone */ }
    }
    sendTabs();
  } else if (msg.type === "focus" && typeof msg.id === "number") {
    try {
      const tab = await chrome.tabs.update(msg.id, { active: true });
      await chrome.windows.update(tab.windowId, { focused: true });
    } catch {}
  } else if (msg.type === "refresh") {
    sendTabs();
  }
}

function sendTabs() {
  clearTimeout(sendTimer);
  sendTimer = setTimeout(async () => {
    if (!ws || ws.readyState !== WebSocket.OPEN) return;
    const tabs = await chrome.tabs.query({});
    ws.send(JSON.stringify({
      type: "tabs",
      tabs: tabs.map((t) => ({
        id: t.id,
        windowId: t.windowId,
        index: t.index,
        title: t.title || t.url || "Untitled",
        url: t.url || "",
        active: !!t.active,
        discarded: !!t.discarded,
        audible: !!t.audible,
        pinned: !!t.pinned,
        iconKey: originOf(t.url),
      })),
    }));
    sendIcons(tabs);
  }, 250);
}

// ---- Favicons: read from Chrome's own favicon cache (no network) and send each site once.
const sentIcons = new Set();

function originOf(url) {
  try {
    const u = new URL(url);
    return u.protocol === "http:" || u.protocol === "https:" ? u.origin : null;
  } catch { return null; }
}

async function sendIcons(tabs) {
  const icons = {};
  for (const t of tabs) {
    const key = originOf(t.url);
    if (!key || sentIcons.has(key)) continue;
    sentIcons.add(key);
    try {
      const res = await fetch(chrome.runtime.getURL(`/_favicon/?pageUrl=${encodeURIComponent(t.url)}&size=32`));
      const bytes = new Uint8Array(await res.arrayBuffer());
      let bin = "";
      for (let i = 0; i < bytes.length; i += 0x8000) bin += String.fromCharCode(...bytes.subarray(i, i + 0x8000));
      icons[key] = btoa(bin);
    } catch { /* no icon: the app shows a globe */ }
  }
  if (Object.keys(icons).length && ws && ws.readyState === WebSocket.OPEN) {
    ws.send(JSON.stringify({ type: "icons", icons }));
  }
}

// Push updates on any tab change.
for (const ev of [chrome.tabs.onCreated, chrome.tabs.onRemoved, chrome.tabs.onActivated,
                  chrome.tabs.onMoved, chrome.tabs.onAttached, chrome.tabs.onDetached,
                  chrome.tabs.onReplaced]) {
  ev.addListener(sendTabs);
}
chrome.tabs.onUpdated.addListener((_id, info) => {
  if ("title" in info || "discarded" in info || "url" in info || "audible" in info || "pinned" in info) sendTabs();
});

// Retry the connection every 30 s (the app may start after Chrome).
if (IS_MAC) chrome.alarms.create("reconnect", { periodInMinutes: 0.5 });
chrome.alarms.onAlarm.addListener(connect);
chrome.runtime.onStartup.addListener(connect);
chrome.runtime.onInstalled.addListener(connect);
connect();
