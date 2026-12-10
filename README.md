# 💤 Tab Discarder

A tiny macOS menu bar app that lists your open Chrome tabs and **discards** the ones you pick. Discarded tabs are unloaded from memory but stay in your tab bar, and reload when you click them.

Built for 8 GB Macs that run out of RAM during dev work.

- **~12 MB RAM, 0% CPU when idle.** Native Swift and AppKit in a single file, with no Electron, Python or SwiftUI.
- **Pick tabs one by one** or discard all background tabs at once, for every window or one window.
- **Live list.** Tabs are grouped by window, and discarded tabs are greyed out with 💤.
- **Hold ⌥** and click to jump to a tab instead of discarding it.
- **Launch at Login** toggle.

In a real test, discarding all background tabs took Chrome from **1,153 MB to 496 MB** and turned memory pressure from yellow to green.

```
 💤  ▾
┌──────────────────────────────────────────────┐
│ 14 tabs · 3 discarded · 11 in memory         │
│ 💤 Discard All Background Tabs               │
├──────────────────────────────────────────────┤
│ Tabs                                         │
│   👁 GitHub – sahil-kk  (active)              │
│   ● YouTube – VLSI lecture                   │
│   💤 Gmail – Inbox                            │
│   ● Stack Overflow – NWListener              │
├──────────────────────────────────────────────┤
│ Launch at Login                              │
│ Set Up Chrome Extension…                     │
│ Quit Tab Discarder                       ⌘Q  │
└──────────────────────────────────────────────┘
```

## How it works

Only a Chrome extension can discard a tab (`chrome.tabs.discard`). So Tab Discarder has two small parts that talk over a local WebSocket:

```
┌──────────────────────┐   ws://127.0.0.1:47821   ┌────────────────────────┐
│  Menu bar app (Swift)│ ◀──── tab list ───────── │ Chrome extension (MV3) │
│  NSStatusItem + menu │ ───── discard / focus ─▶ │ chrome.tabs.discard()  │
└──────────────────────┘                          └────────────────────────┘
```

- The app runs a WebSocket server using Apple's Network framework, bound to `127.0.0.1` only.
- The extension's service worker connects to it, pushes the tab list whenever a tab changes, and carries out discard and focus requests.

**Security:**
- **Origin check.** The app accepts connections only from this extension's fixed ID, which is set by the `key` in `manifest.json`. Websites can't fake the `Origin` header.
- **Shared token.** A random token is created on your machine at the first build and stored in `~/Library/Application Support/TabDiscarder/token`. The extension must send it before the app will act on its messages. No token is stored in this repo.

## Install

Requirements: macOS 14 or later on Apple silicon, the Xcode Command Line Tools (`xcode-select --install`) and Google Chrome.

```bash
git clone https://github.com/sahil-kk/tab-discarder.git
```

```bash
cd tab-discarder && ./build.sh
```

This builds the app, installs it to `~/Applications/Tab Discarder.app` and launches it.

**One-time Chrome setup:**
1. Open `chrome://extensions` and turn on **Developer mode**.
2. Click **Load unpacked**, press ⌘⇧G and paste `~/Library/Application Support/TabDiscarder/ChromeExtension`.
   The menu item **Set Up Chrome Extension…** opens this folder and copies the path for you.
3. Within about 30 seconds the 💤 icon turns from grey to solid. That means it's connected.

## Usage

| Action | What happens |
|---|---|
| Click a tab | Discards it (frees its memory and keeps the tab) |
| ⌥-click a tab | Switches to it in Chrome |
| Click a 💤 tab | Switches to it (Chrome reloads it) |
| **Discard All Background Tabs** | Discards every tab except the visible tab in each window |

The visible tab in each window can't be discarded; that's a Chrome rule. To watch the memory drop, open Chrome's **Window → Task Manager**. Activity Monitor only shows processes, and several tabs often share one process.

## Uninstall

```bash
./uninstall.sh
```

Then remove **Tab Discarder Bridge** from `chrome://extensions`.

## Project layout

```
app/main.swift           menu bar app (WebSocket server + NSMenu UI)
extension/manifest.json  Chrome MV3 manifest (fixed key → fixed extension ID)
extension/background.js  service worker: tab list, discard, focus, reconnect
build.sh                 build, sign (ad-hoc), install, launch
uninstall.sh             remove app and its files
```

## License

[MIT](LICENSE)
