<div align="center">

# 💤 Tab Discarder

**Free up Chrome's memory from your Mac's menu bar.**

A tiny native macOS app that lists your open Chrome tabs and **discards** the ones you pick. Discarded tabs are unloaded from memory but stay in your tab bar, and reload when you click them.

![macOS 14+](https://img.shields.io/badge/macOS-14%2B-black?logo=apple)
![Swift](https://img.shields.io/badge/Swift-AppKit-orange?logo=swift&logoColor=white)
![RAM](https://img.shields.io/badge/RAM-~15%20MB-5e5ce6)
![License: MIT](https://img.shields.io/badge/license-MIT-green)

<img src="media/tab-discarder-demo.gif" alt="Tab Discarder demo: opening the popover, discarding tabs, searching, Discard All, and waking a tab" width="760">

<sub>Animated demo. ▶ <a href="media/tab-discarder-demo.mp4">Full-quality 1080p video (MP4)</a></sub>

</div>

## Why

On an 8 GB Mac, Chrome's background tabs quietly eat the memory your dev tools need. In a real test, discarding every background tab took Chrome from **1,153 MB to 496 MB** and turned memory pressure from yellow to green.

## Features

- **Glass popover in the menu bar** with live counts such as "5 in memory · 2 asleep".
- **Every tab at a glance:** site icon, title and domain, grouped by window.
- **Hover a tab** to show **↗ Switch to** and **💤 Discard**, or just click the row to discard it.
- **Discard All** background tabs in one click, or **Discard window** for a single window.
- **Search** that filters tabs as you type.
- **Sleeping tabs** fade, get a 💤 badge with a little spring, and show an **ASLEEP** pill. Click one to switch to it and wake it up.
- **Launch at login** switch.
- **About 15 MB of RAM and 0% CPU when idle.** Native Swift and AppKit in a single file, with no Electron, Python or SwiftUI.
- **Dark and light mode**, with the Liquid Glass style on macOS 26 and later.

<img src="media/screenshot.png" alt="Tab Discarder popover with all background tabs asleep" width="760">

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
   **Set Up…** in the popover opens this folder and copies the path for you.
3. Within about 30 seconds the 💤 icon turns from grey to solid. That means it's connected.

**Updating:** pull, run `./build.sh` again, then click reload (↻) on **Tab Discarder Bridge** in `chrome://extensions`.

## Usage

| Action | What happens |
|---|---|
| Click the 💤 menu bar icon | Opens the popover (the search box is focused) |
| Click a tab, or hover and click 💤 | Discards it: its memory is freed and the tab stays |
| Hover and click ↗ | Switches to that tab in Chrome |
| Click a sleeping tab | Switches to it (Chrome reloads it) |
| **Discard All** (or Return) | Discards every tab except the visible one in each window |
| **Discard window** | Same, for one window only |
| Esc | Closes the popover |

The visible tab in each window can't be discarded; that's a Chrome rule. To watch the memory drop per tab, open Chrome's **Window → Task Manager**. Activity Monitor only shows processes, and several tabs often share one process.

## How it works

Only a Chrome extension can discard a tab (`chrome.tabs.discard`). So Tab Discarder has two small parts that talk over a local WebSocket:

```
┌───────────────────────────┐  ws://127.0.0.1:47821  ┌──────────────────────────┐
│ Menu bar app (Swift)      │ ◀── tabs + favicons ── │ Chrome extension (MV3)   │
│ NSStatusItem + NSPopover  │ ── discard / focus ──▶ │ chrome.tabs.discard()    │
└───────────────────────────┘                        └──────────────────────────┘
```

- **The app** runs a WebSocket server using Apple's Network framework, bound to `127.0.0.1` only.
- **The extension's service worker** connects to it and pushes the tab list whenever a tab changes. It sends each site's icon once, read from Chrome's own favicon cache with no network requests. It also carries out discard and focus requests.

**Security:**
- **Origin check.** The app accepts connections only from this extension's fixed ID, which is set by the `key` in `manifest.json`. Websites can't fake the `Origin` header.
- **Shared token.** A random token is created on your machine at the first build and stored in `~/Library/Application Support/TabDiscarder/token`. The extension must send it before the app will act on its messages. No token is stored in this repo.

## Uninstall

```bash
./uninstall.sh
```

Then remove **Tab Discarder Bridge** from `chrome://extensions`.

## Project layout

```
app/main.swift           menu bar app: WebSocket server + glass popover UI
extension/manifest.json  Chrome MV3 manifest (fixed key → fixed extension ID)
extension/background.js  service worker: tab list, favicons, discard, focus, reconnect
build.sh                 build, sign (ad-hoc), install, launch
uninstall.sh             remove the app and its files
media/demo/              the demo: scene.html + record.mjs (video), audio.py (soundtrack)
```

The demo video is an animated recreation of the app, rendered frame by frame from `media/demo/scene.html`. Its music and UI sounds are original and synthesized by `media/demo/audio.py`, so there's no third-party audio in it. To regenerate it, you need Google Chrome, `ffmpeg` and Python with `numpy`:

```bash
node media/demo/record.mjs 30 /tmp/silent.mp4
```

```bash
python3 media/demo/audio.py /tmp/soundtrack.wav
```

```bash
ffmpeg -i /tmp/silent.mp4 -i /tmp/soundtrack.wav -map 0:v -map 1:a -c:v copy -af loudnorm=I=-16:TP=-1.5 -c:a aac -b:a 192k -shortest media/tab-discarder-demo.mp4
```

## License

[MIT](LICENSE)
