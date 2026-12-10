// Tab Discarder — a lightweight macOS menu bar app that lists Chrome tabs and
// discards (unloads from memory, without closing) the ones you pick.
// It talks to a small companion Chrome extension over a localhost WebSocket.

import AppKit
import Network
import ServiceManagement

let kPort: UInt16 = 47821
let kToken = "__TOKEN__"
let kExtensionOrigin = "chrome-extension://gcibeombkpafnliacmkookagpgpimgek"

struct Tab: Decodable {
    let id: Int
    let windowId: Int
    let index: Int
    let title: String
    let url: String
    let active: Bool
    let discarded: Bool
    let audible: Bool
    let pinned: Bool
}

private struct Incoming: Decodable {
    let type: String
    let token: String?
    let tabs: [Tab]?
}

// MARK: - WebSocket bridge

final class Bridge {
    private var listener: NWListener?
    private var client: NWConnection?
    var onTabs: (([Tab]) -> Void)?
    var onConnected: ((Bool) -> Void)?
    var isConnected: Bool { client != nil }

    func start() {
        let ws = NWProtocolWebSocket.Options()
        ws.autoReplyPing = true
        ws.maximumMessageSize = 8 * 1024 * 1024
        // Only the companion extension may connect (browsers always send Origin).
        ws.setClientRequestHandler(.main) { _, headers in
            if let origin = headers.first(where: { $0.name.lowercased() == "origin" })?.value,
               origin != kExtensionOrigin {
                return NWProtocolWebSocket.Response(status: .reject, subprotocol: nil)
            }
            return NWProtocolWebSocket.Response(status: .accept, subprotocol: nil)
        }
        let params = NWParameters.tcp
        params.defaultProtocolStack.applicationProtocols.insert(ws, at: 0)
        params.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: NWEndpoint.Port(rawValue: kPort)!)
        params.allowLocalEndpointReuse = true

        do {
            let l = try NWListener(using: params)
            l.newConnectionHandler = { [weak self] conn in self?.accept(conn) }
            l.stateUpdateHandler = { [weak self] state in
                if case .failed = state {
                    self?.listener?.cancel()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 5) { self?.start() }
                }
            }
            l.start(queue: .main)
            listener = l
        } catch {
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in self?.start() }
        }
    }

    private func accept(_ conn: NWConnection) {
        conn.stateUpdateHandler = { [weak self, weak conn] state in
            switch state {
            case .failed, .cancelled:
                if let self, let conn, self.client === conn {
                    self.client = nil
                    self.onConnected?(false)
                }
            default: break
            }
        }
        conn.start(queue: .main)
        receive(conn)
    }

    private func receive(_ conn: NWConnection) {
        conn.receiveMessage { [weak self] data, _, _, error in
            guard let self else { return }
            if error != nil { conn.cancel(); return }
            if let data, !data.isEmpty { self.handle(data, from: conn) }
            if conn.state == .ready { self.receive(conn) }
        }
    }

    private func handle(_ data: Data, from conn: NWConnection) {
        guard let msg = try? JSONDecoder().decode(Incoming.self, from: data) else { return }
        if msg.type == "hello" {
            guard msg.token == kToken else { conn.cancel(); return }
            if let old = client, old !== conn { old.cancel() }
            client = conn
            onConnected?(true)
            return
        }
        guard conn === client else { conn.cancel(); return }  // not authenticated
        if msg.type == "tabs", let tabs = msg.tabs { onTabs?(tabs) }
    }

    func send(_ object: [String: Any]) {
        guard let client, let data = try? JSONSerialization.data(withJSONObject: object) else { return }
        let meta = NWProtocolWebSocket.Metadata(opcode: .text)
        let ctx = NWConnection.ContentContext(identifier: "msg", metadata: [meta])
        client.send(content: data, contentContext: ctx, isComplete: true, completion: .idempotent)
    }
}

// MARK: - Menu bar UI

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private let menu = NSMenu()
    private let bridge = Bridge()
    private var tabs: [Tab] = []
    private var menuOpen = false

    private lazy var extensionDir: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("TabDiscarder/ChromeExtension", isDirectory: true)
    }()

    func applicationDidFinishLaunching(_ note: Notification) {
        installExtensionFiles()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let img = NSImage(systemSymbolName: "moon.zzz", accessibilityDescription: "Tab Discarder")
        img?.isTemplate = true
        statusItem.button?.image = img
        statusItem.button?.toolTip = "Tab Discarder"
        menu.delegate = self
        menu.autoenablesItems = false
        statusItem.menu = menu

        bridge.onTabs = { [weak self] tabs in
            guard let self else { return }
            self.tabs = tabs
            if self.menuOpen { self.rebuild() }
        }
        bridge.onConnected = { [weak self] connected in
            guard let self else { return }
            if !connected { self.tabs = [] }
            self.statusItem.button?.appearsDisabled = !connected
            if self.menuOpen { self.rebuild() }
        }
        statusItem.button?.appearsDisabled = true
        bridge.start()
    }

    /// Copies the bundled Chrome extension to Application Support so Chrome can load it unpacked.
    private func installExtensionFiles() {
        guard let src = Bundle.main.url(forResource: "ChromeExtension", withExtension: nil) else { return }
        let fm = FileManager.default
        try? fm.createDirectory(at: extensionDir, withIntermediateDirectories: true)
        for name in (try? fm.contentsOfDirectory(atPath: src.path)) ?? [] {
            let to = extensionDir.appendingPathComponent(name)
            let from = src.appendingPathComponent(name)
            if fm.contentsEqual(atPath: from.path, andPath: to.path) { continue }
            try? fm.removeItem(at: to)
            try? fm.copyItem(at: from, to: to)
        }
    }

    // NSMenuDelegate
    func menuWillOpen(_ menu: NSMenu) { menuOpen = true; bridge.send(["type": "refresh"]) }
    func menuDidClose(_ menu: NSMenu) { menuOpen = false }
    func menuNeedsUpdate(_ menu: NSMenu) { rebuild() }

    private func rebuild() {
        menu.removeAllItems()

        if !bridge.isConnected {
            menu.addItem(disabled("Chrome extension not connected"))
            menu.addItem(disabled("Open Chrome, then set up the extension (one time)."))
        } else {
            let discarded = tabs.filter { $0.discarded }.count
            menu.addItem(disabled("\(tabs.count) tabs · \(discarded) discarded · \(tabs.count - discarded) in memory"))

            let background = tabs.filter { !$0.active && !$0.discarded }.map { $0.id }
            let all = item("Discard All Background Tabs", #selector(discardMany(_:)), symbol: "moon.zzz.fill")
            all.representedObject = background
            all.isEnabled = !background.isEmpty
            menu.addItem(all)

            var windowOrder: [Int] = []
            for t in tabs where !windowOrder.contains(t.windowId) { windowOrder.append(t.windowId) }
            for (n, wid) in windowOrder.enumerated() {
                let wtabs = tabs.filter { $0.windowId == wid }.sorted { $0.index < $1.index }
                menu.addItem(.separator())
                let live = wtabs.filter { !$0.active && !$0.discarded }.map { $0.id }
                if windowOrder.count > 1 {
                    menu.addItem(NSMenuItem.sectionHeader(title: "Window \(n + 1) — \(wtabs.count) tabs"))
                    let w = item("Discard Background Tabs in This Window", #selector(discardMany(_:)), symbol: "moon.zzz")
                    w.representedObject = live
                    w.isEnabled = !live.isEmpty
                    w.indentationLevel = 1
                    menu.addItem(w)
                } else {
                    menu.addItem(NSMenuItem.sectionHeader(title: "Tabs"))
                }
                for t in wtabs { addTabItems(t) }
            }
        }

        menu.addItem(.separator())
        let login = item("Launch at Login", #selector(toggleLogin(_:)))
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
        menu.addItem(item("Set Up Chrome Extension…", #selector(setUpExtension)))
        let quit = item("Quit Tab Discarder", #selector(NSApplication.terminate(_:)))
        quit.target = NSApp
        quit.keyEquivalent = "q"
        menu.addItem(quit)
    }

    private func addTabItems(_ t: Tab) {
        let title = short(t.title)
        let main: NSMenuItem
        if t.discarded {
            main = item(title, #selector(focusTab(_:)), symbol: "moon.zzz.fill")
            main.attributedTitle = NSAttributedString(string: title, attributes: [.foregroundColor: NSColor.secondaryLabelColor])
            main.toolTip = "Discarded — click to switch to it (it reloads)\n\(t.url)"
        } else if t.active {
            main = item(title + "  (active)", nil, symbol: "eye")
            main.isEnabled = false
            main.toolTip = "The visible tab in its window can't be discarded\n\(t.url)"
        } else {
            main = item(title, #selector(discardOne(_:)), symbol: t.audible ? "speaker.wave.2" : (t.pinned ? "pin" : "circle.fill"))
            main.toolTip = "Click to discard · hold ⌥ to switch to it\n\(t.url)"
        }
        main.representedObject = t.id
        main.indentationLevel = 1
        menu.addItem(main)

        // Hold Option to switch to the tab instead.
        let alt = item("Switch to: " + title, #selector(focusTab(_:)), symbol: "arrow.up.forward.app")
        alt.representedObject = t.id
        alt.indentationLevel = 1
        alt.isAlternate = true
        alt.keyEquivalentModifierMask = .option
        menu.addItem(alt)
    }

    // MARK: Actions

    @objc private func discardOne(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? Int else { return }
        bridge.send(["type": "discard", "ids": [id]])
    }

    @objc private func discardMany(_ sender: NSMenuItem) {
        guard let ids = sender.representedObject as? [Int], !ids.isEmpty else { return }
        bridge.send(["type": "discard", "ids": ids])
    }

    @objc private func focusTab(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? Int else { return }
        bridge.send(["type": "focus", "id": id])
        if let chrome = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.google.Chrome") {
            NSWorkspace.shared.openApplication(at: chrome, configuration: .init())
        }
    }

    @objc private func toggleLogin(_ sender: NSMenuItem) {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            else { try SMAppService.mainApp.register() }
        } catch {
            let a = NSAlert()
            a.messageText = "Couldn't change Launch at Login"
            a.informativeText = error.localizedDescription
            NSApp.activate(ignoringOtherApps: true)
            a.runModal()
        }
    }

    @objc private func setUpExtension() {
        installExtensionFiles()
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(extensionDir.path, forType: .string)
        NSWorkspace.shared.activateFileViewerSelecting([extensionDir])
        let a = NSAlert()
        a.messageText = "Set up the Chrome extension (one time)"
        a.informativeText = """
        1. In Chrome, open chrome://extensions
        2. Turn on "Developer mode" (top right).
        3. Click "Load unpacked" and choose the ChromeExtension folder now selected in Finder. \
        (Its path is copied to your clipboard: in the picker press ⌘⇧G and paste.)

        The menu bar icon turns solid once the extension connects (up to 30 seconds).
        """
        NSApp.activate(ignoringOtherApps: true)
        a.runModal()
    }

    // MARK: Helpers

    private func item(_ title: String, _ action: Selector?, symbol: String? = nil) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: "")
        i.target = self
        if let symbol {
            i.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 11, weight: .regular))
        }
        return i
    }

    private func disabled(_ title: String) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        i.isEnabled = false
        return i
    }

    private func short(_ s: String) -> String {
        let clean = s.replacingOccurrences(of: "\n", with: " ")
        return clean.count > 60 ? String(clean.prefix(57)) + "…" : clean
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
