// Bridge between Chrome and the Tab Discarder menu bar app.
// The app runs a WebSocket server on 127.0.0.1; this worker connects to it,
// pushes the tab list whenever it changes, and discards tabs on request.

const PORT = 47821;
const TOKEN = "__TOKEN__";

let ws = null;
let pingTimer = null;
let sendTimer = null;

function connect() {
  if (ws && (ws.readyState === WebSocket.CONNECTING || ws.readyState === WebSocket.OPEN)) return;
  try {
    ws = new WebSocket(`ws://127.0.0.1:${PORT}`);
  } catch (e) {
    ws = null;
    return;
  }
  ws.onopen = () => {
    ws.send(JSON.stringify({ type: "hello", token: TOKEN }));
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
      })),
    }));
  }, 250);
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
chrome.alarms.create("reconnect", { periodInMinutes: 0.5 });
chrome.alarms.onAlarm.addListener(connect);
chrome.runtime.onStartup.addListener(connect);
chrome.runtime.onInstalled.addListener(connect);
connect();
