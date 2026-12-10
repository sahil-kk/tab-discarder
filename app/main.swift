// Tab Discarder — a lightweight macOS menu bar app that lists Chrome tabs and
// discards (unloads from memory, without closing) the ones you pick.
// It talks to a small companion Chrome extension over a localhost WebSocket.

import AppKit
import Network
import ServiceManagement

let kPort: UInt16 = 47821
let kToken = "__TOKEN__"
let kExtensionOrigin = "chrome-extension://gcibeombkpafnliacmkookagpgpimgek"
let kWidth: CGFloat = 380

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
    let iconKey: String?
}

private struct Incoming: Decodable {
    let type: String
    let token: String?
    let tabs: [Tab]?
    let icons: [String: String]?
}

// MARK: - WebSocket bridge

final class Bridge {
    private var listener: NWListener?
    private var client: NWConnection?
    var onTabs: (([Tab]) -> Void)?
    var onIcons: (([String: String]) -> Void)?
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
        if msg.type == "icons", let icons = msg.icons { onIcons?(icons) }
    }

    func send(_ object: [String: Any]) {
        guard let client, let data = try? JSONSerialization.data(withJSONObject: object) else { return }
        let meta = NWProtocolWebSocket.Metadata(opcode: .text)
        let ctx = NWConnection.ContentContext(identifier: "msg", metadata: [meta])
        client.send(content: data, contentContext: ctx, isComplete: true, completion: .idempotent)
    }
}

// MARK: - Small UI helpers

func label(_ text: String, size: CGFloat, weight: NSFont.Weight = .regular,
           color: NSColor = .labelColor) -> NSTextField {
    let l = NSTextField(labelWithString: text)
    l.font = .systemFont(ofSize: size, weight: weight)
    l.textColor = color
    l.lineBreakMode = .byTruncatingTail
    l.maximumNumberOfLines = 1
    l.translatesAutoresizingMaskIntoConstraints = false
    l.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    return l
}

func symbol(_ name: String, size: CGFloat, weight: NSFont.Weight = .regular) -> NSImage? {
    NSImage(systemSymbolName: name, accessibilityDescription: nil)?
        .withSymbolConfiguration(.init(pointSize: size, weight: weight))
}

func hostName(_ url: String) -> String {
    guard let u = URL(string: url), let h = u.host else { return url.isEmpty ? "—" : url }
    return h.hasPrefix("www.") ? String(h.dropFirst(4)) : h
}

/// Borderless icon button that shows a soft rounded highlight on hover.
final class IconButton: NSButton {
    private var area: NSTrackingArea?
    init(_ name: String, tip: String, target: AnyObject?, action: Selector) {
        super.init(frame: NSRect(x: 0, y: 0, width: 26, height: 26))
        image = symbol(name, size: 12, weight: .semibold)
        isBordered = false
        toolTip = tip
        self.target = target
        self.action = action
        contentTintColor = .secondaryLabelColor
        wantsLayer = true
        layer?.cornerRadius = 7
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: 26).isActive = true
        heightAnchor.constraint(equalToConstant: 26).isActive = true
    }
    required init?(coder: NSCoder) { fatalError() }
    override func updateTrackingAreas() {
        if let area { removeTrackingArea(area) }
        let a = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways], owner: self)
        addTrackingArea(a)
        area = a
    }
    override func mouseEntered(with event: NSEvent) {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.1).cgColor
        }
        contentTintColor = .labelColor
    }
    override func mouseExited(with event: NSEvent) {
        layer?.backgroundColor = nil
        contentTintColor = .secondaryLabelColor
    }
}

final class FlippedView: NSView { override var isFlipped: Bool { true } }

// MARK: - Tab row

final class TabRow: NSView {
    private(set) var tab: Tab
    var onDiscard: ((Int) -> Void)?
    var onFocus: ((Int) -> Void)?

    private let iconTile = NSView()
    private let icon = NSImageView()
    private let sleepBadge = NSImageView()
    private let title = label("", size: 13, weight: .medium)
    private let host = label("", size: 11, color: .secondaryLabelColor)
    private let pill = label("", size: 10, weight: .semibold)
    private let pillBg = NSView()
    private var goButton: IconButton!
    private var sleepButton: IconButton!
    private let text = NSStackView()
    private var area: NSTrackingArea?
    private var hovering = false

    init(tab: Tab, image: NSImage?) {
        self.tab = tab
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 9
        translatesAutoresizingMaskIntoConstraints = false
        heightAnchor.constraint(equalToConstant: 44).isActive = true

        iconTile.wantsLayer = true
        iconTile.layer?.cornerRadius = 7
        iconTile.translatesAutoresizingMaskIntoConstraints = false
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.imageScaling = .scaleProportionallyUpOrDown
        iconTile.addSubview(icon)

        sleepBadge.image = symbol("moon.zzz.fill", size: 8, weight: .bold)
        sleepBadge.contentTintColor = .white
        sleepBadge.wantsLayer = true
        sleepBadge.layer?.backgroundColor = NSColor.systemIndigo.cgColor
        sleepBadge.layer?.cornerRadius = 8
        sleepBadge.translatesAutoresizingMaskIntoConstraints = false

        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 1
        text.translatesAutoresizingMaskIntoConstraints = false
        text.addArrangedSubview(title)
        text.addArrangedSubview(host)
        text.setClippingResistancePriority(.defaultLow, for: .horizontal)
        text.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        pillBg.wantsLayer = true
        pillBg.layer?.cornerRadius = 8
        pillBg.translatesAutoresizingMaskIntoConstraints = false
        pillBg.addSubview(pill)

        goButton = IconButton("arrow.up.forward", tip: "Switch to this tab", target: self, action: #selector(goClicked))
        sleepButton = IconButton("moon.zzz", tip: "Discard (free its memory)", target: self, action: #selector(sleepClicked))
        let buttons = NSStackView(views: [goButton, sleepButton])
        buttons.spacing = 2
        buttons.translatesAutoresizingMaskIntoConstraints = false

        [iconTile, sleepBadge, text, pillBg, buttons].forEach(addSubview)
        NSLayoutConstraint.activate([
            iconTile.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            iconTile.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconTile.widthAnchor.constraint(equalToConstant: 28),
            iconTile.heightAnchor.constraint(equalToConstant: 28),
            icon.centerXAnchor.constraint(equalTo: iconTile.centerXAnchor),
            icon.centerYAnchor.constraint(equalTo: iconTile.centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 16),
            icon.heightAnchor.constraint(equalToConstant: 16),
            sleepBadge.trailingAnchor.constraint(equalTo: iconTile.trailingAnchor, constant: 5),
            sleepBadge.bottomAnchor.constraint(equalTo: iconTile.bottomAnchor, constant: 5),
            sleepBadge.widthAnchor.constraint(equalToConstant: 16),
            sleepBadge.heightAnchor.constraint(equalToConstant: 16),
            text.leadingAnchor.constraint(equalTo: iconTile.trailingAnchor, constant: 10),
            text.centerYAnchor.constraint(equalTo: centerYAnchor),
            text.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -72),
            pill.leadingAnchor.constraint(equalTo: pillBg.leadingAnchor, constant: 7),
            pill.trailingAnchor.constraint(equalTo: pillBg.trailingAnchor, constant: -7),
            pill.centerYAnchor.constraint(equalTo: pillBg.centerYAnchor),
            pillBg.heightAnchor.constraint(equalToConstant: 16),
            pillBg.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            pillBg.centerYAnchor.constraint(equalTo: centerYAnchor),
            buttons.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            buttons.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        update(tab, image: image, animated: false)
    }
    required init?(coder: NSCoder) { fatalError() }

    func update(_ tab: Tab, image: NSImage?, animated: Bool) {
        let wasDiscarded = self.tab.discarded
        self.tab = tab
        title.stringValue = tab.title
        host.stringValue = (tab.pinned ? "📌 " : "") + (tab.audible ? "🔊 " : "") + hostName(tab.url)
        toolTip = tab.url
        icon.image = image ?? symbol("globe", size: 13)
        icon.contentTintColor = image == nil ? .secondaryLabelColor : nil

        if tab.active {
            pill.stringValue = "ACTIVE"
            pill.textColor = .systemGreen
        } else if tab.discarded {
            pill.stringValue = "ASLEEP"
            pill.textColor = .systemIndigo
        }
        sleepBadge.isHidden = !tab.discarded
        refreshAccessories()

        let targetAlpha: CGFloat = tab.discarded ? 0.5 : 1
        if animated && tab.discarded && !wasDiscarded {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.35
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                text.animator().alphaValue = targetAlpha
                iconTile.animator().alphaValue = targetAlpha
            }
            pop(sleepBadge)
        } else {
            text.alphaValue = targetAlpha
            iconTile.alphaValue = targetAlpha
        }
    }

    /// Small spring "pop" for the sleep badge.
    private func pop(_ v: NSView) {
        guard let layer = v.layer else { return }
        v.superview?.layoutSubtreeIfNeeded()
        layer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        layer.position = CGPoint(x: v.frame.midX, y: v.frame.midY)
        let a = CASpringAnimation(keyPath: "transform.scale")
        a.fromValue = 0.2
        a.toValue = 1
        a.damping = 9
        a.stiffness = 260
        a.duration = a.settlingDuration
        layer.add(a, forKey: "pop")
    }

    private func refreshAccessories() {
        let showButtons = hovering && !tab.active
        goButton.isHidden = !showButtons
        sleepButton.isHidden = !showButtons || tab.discarded
        pillBg.isHidden = showButtons || !(tab.active || tab.discarded)
        applyColors()
    }

    /// Layer colors are CGColors, so resolve them for the current light/dark appearance.
    private func applyColors() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            iconTile.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.06).cgColor
            sleepBadge.layer?.backgroundColor = NSColor.systemIndigo.cgColor
            pillBg.layer?.backgroundColor = (tab.active ? NSColor.systemGreen : NSColor.systemIndigo)
                .withAlphaComponent(0.15).cgColor
            layer?.backgroundColor = hovering ? NSColor.labelColor.withAlphaComponent(0.07).cgColor : nil
        }
    }
    override func viewDidChangeEffectiveAppearance() { applyColors() }

    override func updateTrackingAreas() {
        if let area { removeTrackingArea(area) }
        let a = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(a)
        area = a
    }
    override func mouseEntered(with event: NSEvent) { hovering = true; refreshAccessories() }
    override func mouseExited(with event: NSEvent) { hovering = false; refreshAccessories() }
    override func mouseDown(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) {
        guard bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
        if tab.active || tab.discarded { onFocus?(tab.id) } else { onDiscard?(tab.id) }
    }
    @objc private func goClicked() { onFocus?(tab.id) }
    @objc private func sleepClicked() { onDiscard?(tab.id) }
}

// MARK: - Popover panel

final class Panel: NSViewController, NSSearchFieldDelegate {
    var onDiscard: (([Int]) -> Void)?
    var onFocus: ((Int) -> Void)?
    var onSetUp: (() -> Void)?

    private var tabs: [Tab] = []
    private var icons: [String: NSImage] = [:]
    private var connected = false
    private var rows: [Int: TabRow] = [:]

    private let stats = label("", size: 11, color: .secondaryLabelColor)
    private let search = NSSearchField()
    private let list = NSStackView()
    private let scroll = NSScrollView()
    private var scrollHeight: NSLayoutConstraint!
    private let discardAll = NSButton(title: "Discard All", target: nil, action: nil)
    private let emptyState = NSStackView()
    private let emptyTitle = label("", size: 13, weight: .semibold)
    private let emptyBody = NSTextField(wrappingLabelWithString: "")
    private let emptyButton = NSButton(title: "Set Up Extension…", target: nil, action: nil)
    private let loginSwitch = NSSwitch()

    override func loadView() {
        let root = NSStackView()
        root.orientation = .vertical
        root.alignment = .leading
        root.spacing = 10
        root.edgeInsets = NSEdgeInsets(top: 14, left: 12, bottom: 10, right: 12)
        root.translatesAutoresizingMaskIntoConstraints = false

        // Header: gradient tile, title + stats, Discard All
        let tile = NSView()
        tile.wantsLayer = true
        let grad = CAGradientLayer()
        grad.colors = [NSColor(srgbRed: 0.45, green: 0.38, blue: 1, alpha: 1).cgColor,
                       NSColor(srgbRed: 0.69, green: 0.32, blue: 0.95, alpha: 1).cgColor]
        grad.startPoint = CGPoint(x: 0, y: 1)
        grad.endPoint = CGPoint(x: 1, y: 0)
        grad.cornerRadius = 9
        grad.frame = CGRect(x: 0, y: 0, width: 32, height: 32)
        tile.layer?.addSublayer(grad)
        let moon = NSImageView(image: symbol("moon.zzz.fill", size: 15, weight: .semibold)!)
        moon.contentTintColor = .white
        moon.frame = NSRect(x: 0, y: 0, width: 32, height: 32)
        tile.addSubview(moon)
        tile.translatesAutoresizingMaskIntoConstraints = false
        tile.widthAnchor.constraint(equalToConstant: 32).isActive = true
        tile.heightAnchor.constraint(equalToConstant: 32).isActive = true

        let titles = NSStackView(views: [label("Tab Discarder", size: 14, weight: .semibold), stats])
        titles.orientation = .vertical
        titles.alignment = .leading
        titles.spacing = 1

        discardAll.target = self
        discardAll.action = #selector(discardAllClicked)
        discardAll.bezelStyle = .push
        discardAll.bezelColor = .systemIndigo
        discardAll.image = symbol("moon.zzz.fill", size: 11, weight: .semibold)
        discardAll.imagePosition = .imageLeading
        discardAll.keyEquivalent = "\r"
        if #available(macOS 26.0, *) { discardAll.bezelStyle = .glass }

        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        let header = NSStackView(views: [tile, titles, spacer, discardAll])
        header.spacing = 10
        header.alignment = .centerY

        // Search
        search.placeholderString = "Search tabs"
        search.delegate = self
        search.sendsSearchStringImmediately = true
        search.target = self
        search.action = #selector(searchChanged)
        search.controlSize = .large

        // List
        list.orientation = .vertical
        list.alignment = .leading
        list.spacing = 2
        list.translatesAutoresizingMaskIntoConstraints = false
        let doc = FlippedView()
        doc.translatesAutoresizingMaskIntoConstraints = false
        doc.addSubview(list)
        scroll.documentView = doc
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scrollHeight = scroll.heightAnchor.constraint(equalToConstant: 200)
        NSLayoutConstraint.activate([
            list.topAnchor.constraint(equalTo: doc.topAnchor),
            list.leadingAnchor.constraint(equalTo: doc.leadingAnchor),
            list.trailingAnchor.constraint(equalTo: doc.trailingAnchor),
            list.bottomAnchor.constraint(equalTo: doc.bottomAnchor),
            doc.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
            scrollHeight,
        ])

        // Empty / disconnected state
        let emptyIcon = NSImageView(image: symbol("puzzlepiece.extension.fill", size: 26)!)
        emptyIcon.contentTintColor = .tertiaryLabelColor
        emptyBody.font = .systemFont(ofSize: 12)
        emptyBody.textColor = .secondaryLabelColor
        emptyBody.alignment = .center
        emptyBody.preferredMaxLayoutWidth = kWidth - 80
        emptyButton.target = self
        emptyButton.action = #selector(setUpClicked)
        emptyButton.bezelStyle = .push
        if #available(macOS 26.0, *) { emptyButton.bezelStyle = .glass }
        [emptyIcon, emptyTitle, emptyBody, emptyButton].forEach(emptyState.addArrangedSubview)
        emptyState.orientation = .vertical
        emptyState.spacing = 8
        emptyState.edgeInsets = NSEdgeInsets(top: 22, left: 20, bottom: 22, right: 20)
        emptyState.setCustomSpacing(14, after: emptyBody)

        // Footer
        loginSwitch.controlSize = .mini
        loginSwitch.target = self
        loginSwitch.action = #selector(toggleLogin)
        let loginLabel = label("Launch at login", size: 12, color: .secondaryLabelColor)
        let setUp = footerButton("Set Up…", #selector(setUpClicked))
        let quit = footerButton("Quit", #selector(NSApplication.terminate(_:)))
        quit.target = NSApp
        quit.keyEquivalent = "q"
        quit.keyEquivalentModifierMask = .command
        let fSpacer = NSView()
        fSpacer.setContentHuggingPriority(.init(1), for: .horizontal)
        let footer = NSStackView(views: [loginSwitch, loginLabel, fSpacer, setUp, quit])
        footer.spacing = 8
        footer.alignment = .centerY
        let sep = NSBox()
        sep.boxType = .separator

        let parts: [NSView] = [header, search, scroll, emptyState, sep, footer]
        parts.forEach(root.addArrangedSubview)
        for v in parts {
            v.translatesAutoresizingMaskIntoConstraints = false
            v.widthAnchor.constraint(equalTo: root.widthAnchor, constant: -24).isActive = true
        }

        let container = NSView()
        container.addSubview(root)
        NSLayoutConstraint.activate([
            root.topAnchor.constraint(equalTo: container.topAnchor),
            root.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            root.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            root.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            container.widthAnchor.constraint(equalToConstant: kWidth),
        ])
        view = container
        rebuild()
    }

    private func footerButton(_ title: String, _ action: Selector) -> NSButton {
        let b = NSButton(title: title, target: self, action: action)
        b.isBordered = false
        b.font = .systemFont(ofSize: 12)
        b.contentTintColor = .secondaryLabelColor
        return b
    }

    // MARK: Data in

    func setConnected(_ c: Bool) {
        connected = c
        if !c { tabs = [] }
        if isViewLoaded { rebuild() }
    }
    func setTabs(_ t: [Tab]) { tabs = t; if isViewLoaded { rebuild() } }
    func addIcons(_ raw: [String: String]) {
        for (k, b64) in raw {
            if let d = Data(base64Encoded: b64), let img = NSImage(data: d) {
                img.size = NSSize(width: 16, height: 16)
                icons[k] = img
            }
        }
        if isViewLoaded { rebuild() }
    }

    func willShow() {
        loginSwitch.state = SMAppService.mainApp.status == .enabled ? .on : .off
        search.stringValue = ""
        rebuild()
        view.window?.makeFirstResponder(search)
    }

    // MARK: Rendering

    private func rebuild() {
        let discarded = tabs.filter { $0.discarded }.count
        let windows = Set(tabs.map { $0.windowId }).count
        stats.stringValue = connected
            ? "\(tabs.count - discarded) in memory · \(discarded) asleep · \(windows) window\(windows == 1 ? "" : "s")"
            : "Not connected"
        discardAll.isEnabled = tabs.contains { !$0.active && !$0.discarded }
        search.isHidden = !connected

        let q = search.stringValue.lowercased()
        let shown = q.isEmpty ? tabs : tabs.filter {
            $0.title.lowercased().contains(q) || $0.url.lowercased().contains(q)
        }

        list.arrangedSubviews.forEach { $0.removeFromSuperview() }
        var alive = Set<Int>()
        var windowOrder: [Int] = []
        for t in shown where !windowOrder.contains(t.windowId) { windowOrder.append(t.windowId) }
        for (n, wid) in windowOrder.enumerated() {
            let wtabs = shown.filter { $0.windowId == wid }.sorted { $0.index < $1.index }
            if windowOrder.count > 1 {
                let h = sectionHeader(n + 1, wtabs)
                list.addArrangedSubview(h)
                h.widthAnchor.constraint(equalTo: list.widthAnchor).isActive = true
            }
            for t in wtabs {
                let img = t.iconKey.flatMap { icons[$0] }
                let row: TabRow
                if let existing = rows[t.id] {
                    existing.update(t, image: img, animated: true)
                    row = existing
                } else {
                    row = TabRow(tab: t, image: img)
                    row.onDiscard = { [weak self] id in self?.discard([id]) }
                    row.onFocus = { [weak self] id in self?.onFocus?(id) }
                    rows[t.id] = row
                }
                list.addArrangedSubview(row)
                row.widthAnchor.constraint(equalTo: list.widthAnchor).isActive = true
                alive.insert(t.id)
            }
        }
        rows = rows.filter { alive.contains($0.key) }

        let showEmpty = !connected || shown.isEmpty
        emptyState.isHidden = !showEmpty
        scroll.isHidden = showEmpty
        if !connected {
            emptyTitle.stringValue = "Connect Chrome"
            emptyBody.stringValue = "Load the Tab Discarder Bridge extension in Chrome once, and your tabs will show up here."
            emptyButton.isHidden = false
        } else if shown.isEmpty {
            emptyTitle.stringValue = q.isEmpty ? "No tabs open" : "No matches"
            emptyBody.stringValue = q.isEmpty ? "Open some tabs in Chrome." : "No tab matches “\(search.stringValue)”."
            emptyButton.isHidden = true
        }

        list.layoutSubtreeIfNeeded()
        scrollHeight.constant = min(max(list.fittingSize.height, 44), 420)
        view.layoutSubtreeIfNeeded()
        preferredContentSize = view.fittingSize
    }

    private func sectionHeader(_ n: Int, _ wtabs: [Tab]) -> NSView {
        let live = wtabs.contains { !$0.active && !$0.discarded }
        let l = label("WINDOW \(n) · \(wtabs.count) TABS", size: 10, weight: .semibold, color: .tertiaryLabelColor)
        let b = NSButton(title: "Discard window", target: self, action: #selector(discardWindow(_:)))
        b.isBordered = false
        b.font = .systemFont(ofSize: 11, weight: .medium)
        b.contentTintColor = .systemIndigo
        b.isEnabled = live
        b.tag = wtabs.first?.windowId ?? 0
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        let h = NSStackView(views: [l, spacer, b])
        h.edgeInsets = NSEdgeInsets(top: 8, left: 8, bottom: 2, right: 8)
        h.translatesAutoresizingMaskIntoConstraints = false
        return h
    }

    // MARK: Actions

    private func discard(_ ids: [Int]) {
        guard !ids.isEmpty else { return }
        // Optimistic: show them asleep right away; the extension confirms a moment later.
        tabs = tabs.map { t in
            ids.contains(t.id) && !t.active
                ? Tab(id: t.id, windowId: t.windowId, index: t.index, title: t.title, url: t.url, active: t.active,
                      discarded: true, audible: t.audible, pinned: t.pinned, iconKey: t.iconKey)
                : t
        }
        rebuild()
        onDiscard?(ids)
    }

    @objc private func discardAllClicked() {
        discard(tabs.filter { !$0.active && !$0.discarded }.map { $0.id })
    }
    @objc private func discardWindow(_ sender: NSButton) {
        discard(tabs.filter { $0.windowId == sender.tag && !$0.active && !$0.discarded }.map { $0.id })
    }
    @objc private func searchChanged() { rebuild() }
    func controlTextDidChange(_ obj: Notification) { rebuild() }
    @objc private func setUpClicked() { onSetUp?() }
    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            else { try SMAppService.mainApp.register() }
        } catch {
            loginSwitch.state = SMAppService.mainApp.status == .enabled ? .on : .off
        }
    }
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private let popover = NSPopover()
    private let panel = Panel()
    private let bridge = Bridge()

    private lazy var extensionDir: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("TabDiscarder/ChromeExtension", isDirectory: true)
    }()

    func applicationDidFinishLaunching(_ note: Notification) {
        installExtensionFiles()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let img = symbol("moon.zzz", size: 14, weight: .medium)
        img?.isTemplate = true
        statusItem.button?.image = img
        statusItem.button?.toolTip = "Tab Discarder"
        statusItem.button?.target = self
        statusItem.button?.action = #selector(togglePopover)
        statusItem.button?.appearsDisabled = true

        popover.behavior = .transient
        popover.animates = true
        popover.contentViewController = panel

        panel.onDiscard = { [weak self] ids in self?.bridge.send(["type": "discard", "ids": ids]) }
        panel.onFocus = { [weak self] id in self?.focus(id) }
        panel.onSetUp = { [weak self] in self?.setUpExtension() }

        bridge.onTabs = { [weak self] tabs in self?.panel.setTabs(tabs) }
        bridge.onIcons = { [weak self] icons in self?.panel.addIcons(icons) }
        bridge.onConnected = { [weak self] connected in
            self?.statusItem.button?.appearsDisabled = !connected
            self?.panel.setConnected(connected)
        }
        bridge.start()
    }

    @objc private func togglePopover() {
        if popover.isShown { popover.performClose(nil); return }
        guard let button = statusItem.button else { return }
        bridge.send(["type": "refresh"])
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        panel.willShow()
    }

    private func focus(_ id: Int) {
        bridge.send(["type": "focus", "id": id])
        popover.performClose(nil)
        if let chrome = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.google.Chrome") {
            NSWorkspace.shared.openApplication(at: chrome, configuration: .init())
        }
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

    private func setUpExtension() {
        popover.performClose(nil)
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

        Already loaded it before? Just click its reload button (↻) after updating.
        The menu bar icon turns solid once the extension connects (up to 30 seconds).
        """
        NSApp.activate(ignoringOtherApps: true)
        a.runModal()
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
