<div align="center">

# 💤 Tab Discarder

**Free up Chrome's memory from your Mac's menu bar.**

A tiny native macOS app that lists your open Chrome and Edge tabs and **discards** the ones you pick. Discarded tabs are unloaded from memory but stay in your tab bar, and reload when you click them. On **Windows and Linux**, the same thing works as a browser toolbar popup.

![macOS 14+](https://img.shields.io/badge/macOS-14%2B-black?logo=apple)
![Swift](https://img.shields.io/badge/Swift-AppKit-orange?logo=swift&logoColor=white)
![RAM](https://img.shields.io/badge/RAM-~15%20MB-5e5ce6)
![License: MIT](https://img.shields.io/badge/license-MIT-green)

<img src="media/tab-discarder-demo.gif" alt="Tab Discarder demo: opening the popover, discarding tabs, searching, Discard All, and waking a tab" width="760">

<sub>Animated demo. ▶ <a href="media/tab-discarder-demo.mp4">Full-quality 1080p video with sound (MP4)</a></sub>

</div>

<br>

## 🤔 Why

On an 8 GB Mac, Chrome's background tabs quietly eat the memory your dev tools need. One click puts them to sleep.

<div align="center">

| | Before | After **Discard All** |
|:--|:--:|:--:|
| **Chrome memory** | 1,153 MB | **496 MB** &nbsp;(−57%) |
| **Memory pressure** | 🟡 High | 🟢 Normal |
| **Your tabs** | All open | Still all open |

<sub>Measured on a MacBook Air M2 with 8 GB of RAM.</sub>

</div>

<br>

## ✨ Features

<table>
<tr>
<td width="50%" valign="top">

### 🪟 Glass popover
Lives in your menu bar with live counts, like *"5 in memory · 2 asleep"*.

</td>
<td width="50%" valign="top">

### 🔍 Every tab at a glance
Site icon, title and domain for each tab, grouped by browser and window, with search as you type. Works with **Chrome and Edge**, even both at once.

</td>
</tr>
<tr>
<td valign="top">

### 💤 Discard your way
Click a tab, hover and hit 💤, or use **Discard All** or **Discard window**.

</td>
<td valign="top">

### ⏰ Wake with one click
Sleeping tabs fade and get an **ASLEEP** badge. Click one to jump to it and reload it.

</td>
</tr>
<tr>
<td valign="top">

### 🪶 Featherweight
About **15 MB of RAM** and 0% CPU when idle. Native Swift and AppKit, with no Electron.

</td>
<td valign="top">

### 🌗 Feels native
Dark and light mode, the Liquid Glass style on macOS 26 and later, and a launch-at-login switch.

</td>
</tr>
</table>

<div align="center">
<br>
<img src="media/screenshot.png" alt="Tab Discarder popover with all background tabs asleep" width="760">
</div>

<br>

## 🚀 Install

| You're on | Get | You can use it from |
|:--|:--|:--|
| 🍎 **macOS** | The menu bar app + the extension | Your Mac's menu bar *and* the browser toolbar |
| 🪟 **Windows** or 🐧 **Linux** | Just the extension | The browser toolbar |

### 🍎 macOS

> **You need:** an Apple silicon Mac on macOS 14 or later, Google Chrome or Microsoft Edge, and the Xcode Command Line Tools (`xcode-select --install`).

#### ① Install the app

```bash
git clone https://github.com/sahil-kk/tab-discarder.git && cd tab-discarder && ./build.sh
```

#### ② Add the browser extension (one time only)

**Google Chrome**

1. Open `chrome://extensions` and turn on **Developer mode** (top right).
2. Click **Load unpacked**. In the folder picker, press <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>G</kbd>, paste this path and choose the folder:

```
~/Library/Application Support/TabDiscarder/ChromeExtension
```

**Microsoft Edge**

1. Open `edge://extensions` and turn on **Developer mode** (in the left sidebar).
2. Click **Load unpacked** (top of the page). In the folder picker, press <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>G</kbd>, paste this path and choose the folder:

```
~/Library/Application Support/TabDiscarder/ChromeExtension
```

**That's it.** The menu bar icon lights up within 30 seconds. 🎉 Using both browsers? Do both.

> [!TIP]
> **To update:** run `git pull && ./build.sh`, then click ↻ on the extension in `chrome://extensions` (or `edge://extensions`).

### 🪟 Windows & 🐧 Linux

No app needed: the extension has its own popup in the browser toolbar, with the same search, 💤 buttons and Discard All. It works in Chrome, Edge, Brave and other Chromium browsers.

1. **Download** this repo: click the green **Code** button above → **Download ZIP**, then unzip it.
2. Open `chrome://extensions` (in Edge: `edge://extensions`) and turn on **Developer mode**.
3. Click **Load unpacked** and choose the **`extension`** folder inside the unzipped repo.
4. Click the 🧩 puzzle-piece icon in the toolbar and **pin** Tab Discarder.

**That's it.** Click the 💤 icon in your toolbar to see your tabs.

<p align="center"><img src="media/popup.png" alt="The Tab Discarder toolbar popup with background tabs asleep" width="380"></p>

<br>

## 🖱️ Usage

| Do this | To |
|:--|:--|
| Click the menu bar icon | Open Tab Discarder (the search box is ready for typing) |
| Click a tab, or hover and click **💤** | **Discard** it: its memory is freed and the tab stays |
| Hover and click **↗** | Switch to that tab in Chrome |
| Click a sleeping tab | Wake it up and switch to it |
| **Discard All** or <kbd>Return</kbd> | Discard every background tab |
| **Discard window** | Discard every background tab in one window |
| <kbd>Esc</kbd> | Close the popover |

> [!NOTE]
> Chrome never discards the tab you're looking at in each window. To see each tab's memory, open Chrome's **Window → Task Manager**. Activity Monitor can be misleading, because several tabs often share one process.

<br>

## ⚙️ How it works

Only a browser extension can discard a tab, so Tab Discarder is two small parts that talk over a private local connection:

<div align="center">
<table>
<tr>
<td align="center" width="200"><h3>💤</h3><b>Menu bar app</b><br><sub>Swift · AppKit</sub></td>
<td align="center" width="200"><sub>discard, switch</sub><br>⟶<br>⟵<br><sub>tabs, site icons</sub></td>
<td align="center" width="200"><h3>🧩</h3><b>Chrome extension</b><br><sub>chrome.tabs.discard()</sub></td>
</tr>
</table>
</div>

- **The app** runs a tiny WebSocket server on `127.0.0.1` only, so nothing leaves your Mac.
- **The extension** sends the tab list whenever a tab changes. It reads site icons from Chrome's own cache, with no network requests.

> [!IMPORTANT]
> **Only the extension can talk to the app.** The app accepts connections only from this extension's fixed ID, and each install creates its own secret token in `~/Library/Application Support/TabDiscarder/token`. No token is stored in this repo.

<br>

## 📦 More

<details>
<summary><b>Uninstall</b></summary>

<br>

```bash
./uninstall.sh
```

Then remove **Tab Discarder Bridge** from `chrome://extensions`.

</details>

<details>
<summary><b>Project layout</b></summary>

<br>

| Path | What it is |
|:--|:--|
| `app/main.swift` | The menu bar app: WebSocket server and glass popover UI |
| `extension/manifest.json` | Chrome extension manifest (its fixed key gives a fixed extension ID) |
| `extension/background.js` | Service worker: tab list, site icons, discard, switch, reconnect |
| `build.sh` | Builds, signs (ad-hoc), installs and launches the app |
| `uninstall.sh` | Removes the app and its files |
| `media/demo/` | Everything that makes the demo video |

</details>

<details>
<summary><b>How the demo video was made</b></summary>

<br>

The video is an animated recreation of the app, rendered frame by frame from `media/demo/scene.html` with headless Chrome. Its music and UI sounds are original and synthesized by `media/demo/audio.py`, so there's no third-party audio in it.

To rebuild it, you need Google Chrome, `ffmpeg` and Python with `numpy`:

```bash
node media/demo/record.mjs 30 /tmp/silent.mp4
```

```bash
python3 media/demo/audio.py /tmp/soundtrack.wav
```

```bash
ffmpeg -i /tmp/silent.mp4 -i /tmp/soundtrack.wav -map 0:v -map 1:a -c:v copy -af loudnorm=I=-16:TP=-1.5 -c:a aac -b:a 192k -shortest media/tab-discarder-demo.mp4
```

</details>

<br>

<div align="center">

**MIT licensed** · Built on an 8 GB MacBook Air by [@sahil-kk](https://github.com/sahil-kk)

If it saved you some RAM, a ⭐ would be lovely.

</div>
