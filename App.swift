import Cocoa
import SystemConfiguration
import Darwin

let sessionPath = "/private/var/run/local.ps5link.session"
let revealNotification = Notification.Name("local.ps5link.reveal")
var instanceLock: Int32 = -1

// An OS lock covers copies opened from different folders and simultaneous launches.
// The kernel releases it even if the UI crashes. It never controls the sharing worker.
func claimUIInstance() throws -> Bool {
    let ownPID = ProcessInfo.processInfo.processIdentifier
    let ownStart = NSRunningApplication.current.launchDate ?? Date()
    let older = NSRunningApplication.runningApplications(withBundleIdentifier: "local.ps5link.app")
        .filter { app in
            guard app.processIdentifier != ownPID, !app.isTerminated else { return false }
            let start = app.launchDate ?? .distantPast
            return start < ownStart || (start == ownStart && app.processIdentifier < ownPID)
        }
    if let app = older.first {
        app.activate(options: [.activateIgnoringOtherApps])
        DistributedNotificationCenter.default().postNotificationName(revealNotification, object: nil, userInfo: nil, deliverImmediately: true)
        return false
    }
    let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("PS5 Link", isDirectory: true)
    try FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
    instanceLock = open(support.appendingPathComponent("ui.lock").path, O_CREAT | O_RDWR | O_NOFOLLOW, 0o600)
    guard instanceLock >= 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
    if flock(instanceLock, LOCK_EX | LOCK_NB) != 0 {
        let code = errno
        close(instanceLock); instanceLock = -1
        if code == EWOULDBLOCK {
            DistributedNotificationCenter.default().postNotificationName(revealNotification, object: nil, userInfo: nil, deliverImmediately: true)
            return false
        }
        throw NSError(domain: NSPOSIXErrorDomain, code: Int(code))
    }
    return true
}

struct SharingStatus {
    var phase = "stopped"
    var message = "Connect the monitor or Ethernet adapter, then choose Start Sharing."
    var lan = ""
    var wifi = ""
    var updated: TimeInterval = 0
    init(_ text: String = "") {
        for line in text.split(separator: "\n") {
            let parts = line.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2 else { continue }
            let value = String(parts[1])
            switch parts[0] {
            case "phase": phase = value
            case "message": message = value
            case "lan": lan = value
            case "wifi": wifi = value
            case "updated": updated = Double(value) ?? 0
            default: break
            }
        }
    }
    var requested: Bool { FileManager.default.fileExists(atPath: sessionPath + "/enabled") }
    var fresh: Bool { updated > 0 && Date().timeIntervalSince1970 - updated < 90 }
}

func linkInfo(_ name: String) -> (active: Bool, sent: UInt32?, received: UInt32?) {
    var first: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&first) == 0, let start = first else { return (false, nil, nil) }
    defer { freeifaddrs(first) }
    var cursor: UnsafeMutablePointer<ifaddrs>? = start
    while let current = cursor {
        let item = current.pointee
        if String(cString: item.ifa_name) == name,
           item.ifa_addr?.pointee.sa_family == UInt8(AF_LINK), let raw = item.ifa_data {
            let counters = raw.assumingMemoryBound(to: if_data.self).pointee
            return ((item.ifa_flags & UInt32(IFF_RUNNING)) != 0, counters.ifi_obytes, counters.ifi_ibytes)
        }
        cursor = item.ifa_next
    }
    return (false, nil, nil)
}

func shellQuote(_ input: String) -> String { "'" + input.replacingOccurrences(of: "'", with: "'\\''") + "'" }
func appleQuote(_ input: String) -> String {
    "\"" + input.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
}

enum LinkIndicator: String, CaseIterable {
    case off, active, waiting, working, error
    var color: NSColor {
        switch self {
        case .off: return .secondaryLabelColor
        case .active: return .systemGreen
        case .waiting: return .systemOrange
        case .working: return .systemBlue
        case .error: return .systemRed
        }
    }
}

func coloredSymbol(_ name: String, color: NSColor, size: CGFloat = 18) -> NSImage {
    let bounds = NSRect(x: 0, y: 0, width: size, height: size)
    let symbol = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
        .withSymbolConfiguration(.init(pointSize: size - 2, weight: .semibold))
    let result = NSImage(size: bounds.size, flipped: false) { rect in
        if let symbol {
            let ratio = symbol.size.width / symbol.size.height
            let w = min(rect.width, rect.height * ratio)
            let h = w / ratio
            symbol.draw(in: NSRect(x: (rect.width - w) / 2, y: (rect.height - h) / 2, width: w, height: h))
        }
        color.setFill()
        rect.fill(using: .sourceIn)
        return true
    }
    result.isTemplate = false
    return result
}

final class CardView: NSView {
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() {
        layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor
        layer?.cornerRadius = 14
        layer?.borderWidth = 1
        layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.4).cgColor
    }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); needsDisplay = true }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    var window: NSWindow!
    var statusItem: NSStatusItem!
    var statusLabel = NSTextField(labelWithString: "Sharing is off")
    var detailLabel = NSTextField(wrappingLabelWithString: "")
    var downloadValue = NSTextField(labelWithString: "—")
    var uploadValue = NSTextField(labelWithString: "—")
    var statusDot = NSImageView()
    var setupSection = NSStackView()
    var setupToggle = NSButton()
    var setupExpanded = false
    var lastIndicator: LinkIndicator?
    var busyAction = ""
    var copiedButton = NSButton()
    var adapterPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    var refreshButton = NSButton()
    var startButton = NSButton()
    var stopButton = NSButton()
    let quickMenu = NSMenu()
    let panelStatus = NSMenuItem(title: "Sharing is off", action: nil, keyEquivalent: "")
    let trafficHeader = NSMenuItem(title: "Live PS5 traffic", action: nil, keyEquivalent: "")
    let panelDownload = NSTextField(labelWithString: "—")
    let panelUpload = NSTextField(labelWithString: "—")
    let graph = TrafficGraph()
    var panelAction = NSMenuItem()
    var list: [Adapter] = []
    var ethernetObserver: EthernetObserver?
    var manualAdapterMAC: String? = UserDefaults.standard.string(forKey: "manualAdapterMAC")
    var timer: Timer?
    var statusWatcher: DispatchSourceFileSystemObject?
    var watchedPath = ""
    var menuIsOpen = false
    var settingUp = false
    var busy = false
    var lastCounters: (name: String, sent: UInt32, received: UInt32, time: TimeInterval)?
    var lastPhase = ""
    var quitAfterStop = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(showWindow), name: revealNotification, object: nil)
        buildWindow()
        buildMenu()
        refreshAdapters()
        ethernetObserver = EthernetObserver { [weak self] in self?.refreshAdapters() }
        update()
        observeStatus()
        showWindow()
    }

    // Native filesystem notifications update status without a background polling loop.
    func observeStatus() {
        let target = FileManager.default.fileExists(atPath: sessionPath) ? sessionPath : "/private/var/run"
        guard watchedPath != target else { return }
        statusWatcher?.cancel()
        let fd = open(target, O_EVTONLY)
        guard fd >= 0 else { return }
        watchedPath = target
        let watcher = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename, .delete], queue: .main)
        watcher.setEventHandler { [weak self] in
            self?.observeStatus()
            self?.update()
        }
        watcher.setCancelHandler { close(fd) }
        statusWatcher = watcher
        watcher.resume()
    }

    // Sample counters only while a person can see them. Hidden/off = no sampling timer.
    func configureSampling() {
        let visible = (window.isVisible && !window.isMiniaturized) || menuIsOpen
        if visible && currentStatus().requested {
            if timer == nil {
                let sampler = Timer(timeInterval: 2, repeats: true) { [weak self] _ in self?.update() }
                sampler.tolerance = 0.4
                RunLoop.main.add(sampler, forMode: .common)
                timer = sampler
            }
        } else {
            timer?.invalidate(); timer = nil; lastCounters = nil; graph.clear()
        }
    }
    func menuNeedsUpdate(_ menu: NSMenu) {
        update()
        // Change menu geometry only before native tracking, never under the pointer.
        trafficHeader.isHidden = lastIndicator != .active
        panelStatus.isHidden = !trafficHeader.isHidden
    }
    func menuWillOpen(_ menu: NSMenu) { menuIsOpen = true; configureSampling() }
    func menuDidClose(_ menu: NSMenu) { menuIsOpen = false; configureSampling() }

    func windowWillClose(_ notification: Notification) {
        if !menuIsOpen { timer?.invalidate(); timer = nil; lastCounters = nil }
    }
    func windowDidMiniaturize(_ notification: Notification) { configureSampling() }
    func windowDidDeminiaturize(_ notification: Notification) { update() }

    func label(_ text: String, size: CGFloat = 13, weight: NSFont.Weight = .regular) -> NSTextField {
        let field = NSTextField(wrappingLabelWithString: text)
        field.font = NSFont.systemFont(ofSize: size, weight: weight)
        field.isSelectable = true
        return field
    }

    func column(_ views: [NSView], spacing: CGFloat = 8) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = .vertical; stack.alignment = .leading; stack.spacing = spacing
        return stack
    }
    func row(_ views: [NSView], spacing: CGFloat = 10) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = .horizontal; stack.alignment = .centerY; stack.spacing = spacing
        return stack
    }
    func pin(_ view: NSView, inside parent: NSView, inset: CGFloat) {
        view.translatesAutoresizingMaskIntoConstraints = false
        parent.addSubview(view)
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: parent.leadingAnchor, constant: inset),
            view.trailingAnchor.constraint(equalTo: parent.trailingAnchor, constant: -inset),
            view.topAnchor.constraint(equalTo: parent.topAnchor, constant: inset),
            view.bottomAnchor.constraint(equalTo: parent.bottomAnchor, constant: -inset)
        ])
    }
    func quietButton(_ title: String, action: Selector) -> NSButton {
        let button = NSButton(title: title, target: self, action: action)
        button.bezelStyle = .recessed; button.isBordered = false
        button.font = .systemFont(ofSize: 12)
        button.contentTintColor = .secondaryLabelColor
        return button
    }
    func metric(_ title: String, value: NSTextField) -> NSStackView {
        let caption = label(title, size: 11, weight: .medium)
        caption.textColor = .secondaryLabelColor
        value.font = .monospacedDigitSystemFont(ofSize: 24, weight: .medium)
        value.setAccessibilityLabel(title + ", megabytes per second")
        return column([caption, value], spacing: 5)
    }
    func setRates(_ download: Double? = nil, _ upload: Double? = nil) {
        for (field, value) in [(downloadValue, download), (uploadValue, upload)] {
            let text = NSMutableAttributedString(string: value.map { String(format: "%.2f", $0) } ?? "—",
                attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 24, weight: .medium), .foregroundColor: NSColor.labelColor])
            text.append(NSAttributedString(string: " MB/s", attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor]))
            field.attributedStringValue = text
        }
        panelDownload.stringValue = trafficRate(download)
        panelUpload.stringValue = trafficRate(upload)
        if let download, let upload { graph.append(download: download, upload: upload) }
        else { graph.clear() }
    }

    func buildWindow() {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 490, height: 465),
                          styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        window.title = "PS5 Link"
        window.titlebarAppearsTransparent = true
        window.delegate = self
        window.isReleasedWhenClosed = false
        window.center()
        let stack = column([], spacing: 16)
        stack.translatesAutoresizingMaskIntoConstraints = false
        window.contentView!.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: window.contentView!.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: window.contentView!.trailingAnchor, constant: -24),
            stack.topAnchor.constraint(equalTo: window.contentView!.topAnchor, constant: 20)
        ])
        let brand = NSImageView()
        brand.image = NSImage(named: NSImage.Name("AppIcon")) ?? NSApp.applicationIconImage
        brand.imageScaling = .scaleProportionallyUpOrDown
        brand.widthAnchor.constraint(equalToConstant: 42).isActive = true
        brand.heightAnchor.constraint(equalToConstant: 42).isActive = true
        let subtitle = label("Your Mac’s Wi-Fi, connected to your PS5.", size: 12)
        subtitle.textColor = .secondaryLabelColor
        stack.addArrangedSubview(row([brand, column([label("PS5 Link", size: 21, weight: .semibold), subtitle], spacing: 3)], spacing: 12))

        statusDot.image = coloredSymbol("circle.fill", color: .secondaryLabelColor, size: 10)
        statusDot.widthAnchor.constraint(equalToConstant: 10).isActive = true
        statusDot.heightAnchor.constraint(equalToConstant: 10).isActive = true
        statusLabel.font = .systemFont(ofSize: 17, weight: .semibold)
        let statusRow = row([statusDot, statusLabel], spacing: 8)
        detailLabel.font = .systemFont(ofSize: 12)
        detailLabel.textColor = .secondaryLabelColor
        detailLabel.maximumNumberOfLines = 3
        detailLabel.heightAnchor.constraint(equalToConstant: 34).isActive = true
        let metrics = row([metric("↓  TO PS5", value: downloadValue), metric("↑  FROM PS5", value: uploadValue)])
        metrics.distribution = .fillEqually
        metrics.toolTip = "Live Ethernet traffic, including overhead. 1 MB/s is approximately 8 Mbps."
        startButton = NSButton(title: "Start Sharing", target: self, action: #selector(startSharing))
        stopButton = NSButton(title: "Stop Sharing", target: self, action: #selector(stopSharing))
        for button in [startButton, stopButton] {
            button.bezelStyle = .rounded; button.controlSize = .large
            button.font = .systemFont(ofSize: 13, weight: .semibold)
            button.heightAnchor.constraint(equalToConstant: 34).isActive = true
            button.toolTip = "Administrator approval is needed once for setup, not for each Start or Stop."
        }
        startButton.keyEquivalent = "\r"
        let actions = column([startButton, stopButton], spacing: 0)
        actions.detachesHiddenViews = true
        let contents = column([statusRow, detailLabel, metrics, actions], spacing: 12)
        let card = CardView(); card.wantsLayer = true
        pin(contents, inside: card, inset: 18)
        for child in [detailLabel, metrics, actions] as [NSView] {
            child.widthAnchor.constraint(equalTo: contents.widthAnchor).isActive = true
        }
        for button in [startButton, stopButton] { button.widthAnchor.constraint(equalTo: actions.widthAnchor).isActive = true }
        stack.addArrangedSubview(card)
        card.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        let adapterCaption = label("ETHERNET ADAPTER", size: 10, weight: .semibold)
        adapterCaption.textColor = .secondaryLabelColor
        adapterPopup.setAccessibilityLabel("Ethernet adapter connected to the PS5")
        adapterPopup.target = self; adapterPopup.action = #selector(adapterChanged)
        adapterPopup.font = .systemFont(ofSize: 12)
        refreshButton = NSButton(image: NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: "Refresh adapters")!, target: self, action: #selector(refreshAdapters))
        refreshButton.bezelStyle = .recessed; refreshButton.isBordered = false
        refreshButton.toolTip = "Refresh Ethernet adapters"
        refreshButton.setAccessibilityLabel("Refresh Ethernet adapters")
        let adapterRow = row([adapterPopup, refreshButton], spacing: 8)
        adapterPopup.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let adapterGroup = column([adapterCaption, adapterRow], spacing: 6)
        stack.addArrangedSubview(adapterGroup)
        adapterGroup.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        adapterRow.widthAnchor.constraint(equalTo: adapterGroup.widthAnchor).isActive = true

        setupToggle = quietButton("PS5 setup · one time", action: #selector(toggleSetup))
        setupToggle.image = NSImage(systemSymbolName: "chevron.right", accessibilityDescription: nil)
        setupToggle.imagePosition = .imageLeading
        setupToggle.setAccessibilityLabel("Show or hide one-time PS5 network settings")
        stack.addArrangedSubview(setupToggle)
        setupSection = column([], spacing: 8)
        let help = label("On your PS5, open Wired LAN → Advanced Settings.", size: 11)
        help.textColor = .secondaryLabelColor
        setupSection.addArrangedSubview(help)
        for (key, value) in [("IP address", "192.168.73.2"), ("Subnet mask", "255.255.255.0"), ("Gateway", "192.168.73.1"), ("DNS", "1.1.1.1  /  8.8.8.8"), ("MTU / Proxy", "Automatic / Do Not Use")] {
            let name = label(key, size: 11); name.textColor = .secondaryLabelColor
            name.widthAnchor.constraint(equalToConstant: 100).isActive = true
            let val = label(value, size: 11)
            val.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
            setupSection.addArrangedSubview(row([name, val], spacing: 12))
        }
        copiedButton = quietButton("Copy settings", action: #selector(copySettings))
        setupSection.addArrangedSubview(copiedButton)
        setupSection.isHidden = true
        stack.addArrangedSubview(setupSection)
        setupSection.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        stack.detachesHiddenViews = true

        let foot = row([quietButton("Setup guide", action: #selector(openGuide)), quietButton("Diagnostics", action: #selector(openDiagnostics))], spacing: 16)
        stack.addArrangedSubview(foot)
        let note = label("Keep your Mac powered and its lid open while sharing.", size: 10)
        note.textColor = .tertiaryLabelColor
        stack.addArrangedSubview(note)
    }
    @objc func toggleSetup() {
        setupExpanded.toggle()
        setupSection.isHidden = !setupExpanded
        setupToggle.image = NSImage(systemSymbolName: setupExpanded ? "chevron.down" : "chevron.right", accessibilityDescription: nil)
        setupToggle.setAccessibilityValue(setupExpanded ? "Expanded" : "Collapsed")
        var frame = window.frame
        let height: CGFloat = setupExpanded ? 630 : 465
        let target = height + (window.frame.height - window.contentLayoutRect.height)
        frame.origin.y -= target - frame.height
        frame.size.height = target
        window.setFrame(frame, display: true)
    }

    func buildMenu() {
        statusItem = NSStatusBar.system.statusItem(withLength: 30)
        statusItem.button?.title = ""
        statusItem.button?.image = coloredSymbol("gamecontroller", color: .secondaryLabelColor, size: 22)
        statusItem.button?.setAccessibilityLabel("PS5 Link quick view")
        buildPanel()
        statusItem.menu = quickMenu
        let main = NSMenu()
        let appRoot = NSMenuItem()
        let appMenu = NSMenu()
        let quitMain = NSMenuItem(title: "Quit PS5 Link…", action: #selector(quitApp), keyEquivalent: "q")
        quitMain.target = self
        let remove = NSMenuItem(title: "Remove Background Service…", action: #selector(removeService), keyEquivalent: "")
        remove.target = self; appMenu.addItem(remove)
        appMenu.addItem(.separator())
        appMenu.addItem(quitMain)
        appRoot.submenu = appMenu
        main.addItem(appRoot)
        let editRoot = NSMenuItem(title: "Edit", action: nil, keyEquivalent: "")
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editRoot.submenu = editMenu
        main.addItem(editRoot)
        NSApp.mainMenu = main
    }

    func buildPanel() {
        // Native menu tracking keeps the menu bar revealed in full-screen Spaces.
        // The custom header is display-only; commands use standard NSMenuItems.
        quickMenu.delegate = self
        quickMenu.autoenablesItems = false
        let base = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 126))
        let card = CardView(); card.wantsLayer = true
        pin(card, inside: base, inset: 8)
        let down = metric("↓  Download", value: panelDownload)
        let up = metric("↑  Upload", value: panelUpload)
        (down.arrangedSubviews.first as? NSTextField)?.textColor = .systemGreen
        (up.arrangedSubviews.first as? NSTextField)?.textColor = .systemBlue
        graph.setAccessibilityElement(true)
        graph.setAccessibilityLabel("Recent Ethernet traffic; green downloads to PS5, blue uploads from PS5")
        for field in [panelDownload, panelUpload] { field.font = .monospacedDigitSystemFont(ofSize: 20, weight: .semibold) }
        let numbers = row([down, up], spacing: 12); numbers.distribution = .fillEqually
        let inner = column([numbers, graph], spacing: 8)
        pin(inner, inside: card, inset: 12)
        for view in [numbers, graph] as [NSView] { view.widthAnchor.constraint(equalTo: inner.widthAnchor).isActive = true }
        graph.heightAnchor.constraint(equalToConstant: 36).isActive = true
        graph.toolTip = "Last 60 seconds. Green: download to PS5. Blue: upload from PS5. Ethernet traffic includes overhead; this is not an internet speed test."
        panelDownload.setAccessibilityLabel("Download to PS5")
        panelUpload.setAccessibilityLabel("Upload from PS5")
        // Labels in a menu header should not consume clicks or start text selection.
        func makeDisplayOnly(_ view: NSView) {
            if let label = view as? NSTextField { label.isSelectable = false }
            for child in view.subviews { makeDisplayOnly(child) }
        }
        makeDisplayOnly(base)
        base.layoutSubtreeIfNeeded()
        trafficHeader.view = base
        quickMenu.addItem(trafficHeader)
        panelStatus.isEnabled = false
        quickMenu.addItem(panelStatus)
        quickMenu.addItem(.separator())
        panelAction = NSMenuItem(title: "Start Sharing", action: #selector(panelToggleSharing), keyEquivalent: "")
        panelAction.target = self
        quickMenu.addItem(panelAction)
        let settings = NSMenuItem(title: "Open PS5 Link…", action: #selector(showWindow), keyEquivalent: "")
        settings.target = self; quickMenu.addItem(settings)
        quickMenu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit PS5 Link…", action: #selector(quitApp), keyEquivalent: "")
        quit.target = self; quickMenu.addItem(quit)
    }
    @objc func panelToggleSharing() {
        if startButton.isHidden { stopSharing() } else { startSharing() }
    }

    @objc func showWindow() {
        quickMenu.cancelTracking()
        activateApp()
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
        update()
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        // Keep an open quick view focused instead of dismissing it on activation.
        if menuIsOpen { return true }
        showWindow(); return true
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func sessionValue(_ name: String) -> String? {
        let value = (try? String(contentsOfFile: sessionPath + "/" + name, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines)
        return value?.isEmpty == false ? value : nil
    }
    @objc func refreshAdapters() {
        list = ethernetAdapters(ownedMAC: currentStatus().requested ? sessionValue("mac") : nil)
        adapterPopup.removeAllItems()
        adapterPopup.addItem(withTitle: "Automatic")
        adapterPopup.lastItem?.representedObject = "auto"
        for adapter in list {
            let state = adapter.occupied ? "In use" : (adapter.active ? "Connected" : "No cable link")
            adapterPopup.addItem(withTitle: "\(adapter.name) · \(adapter.bsd) · \(state)")
            adapterPopup.lastItem?.representedObject = adapter.mac
        }
        if let mac = manualAdapterMAC {
            if let index = list.firstIndex(where: { $0.mac == mac }) { adapterPopup.selectItem(at: index + 1) }
            else {
                adapterPopup.addItem(withTitle: "Selected adapter disconnected")
                adapterPopup.lastItem?.representedObject = mac
                adapterPopup.selectItem(at: adapterPopup.numberOfItems - 1)
            }
        } else { adapterPopup.selectItem(at: 0) }
        update()
    }
    @objc func adapterChanged() {
        let selected = adapterPopup.selectedItem?.representedObject as? String
        manualAdapterMAC = selected == "auto" ? nil : selected
        if let mac = manualAdapterMAC { UserDefaults.standard.set(mac, forKey: "manualAdapterMAC") }
        else { UserDefaults.standard.removeObject(forKey: "manualAdapterMAC") }
        update()
    }
    func automaticSelection() -> AdapterSelection {
        selectAdapter(list, preferredMAC: sessionValue("mac"))
    }
    func updateAdapterCaption(_ state: SharingStatus) {
        let caption: String
        if state.requested, let connected = list.first(where: { $0.bsd == state.lan }) {
            caption = "Automatic — " + connected.name
        } else {
            switch automaticSelection() {
            case .selected(let adapter): caption = "Automatic — " + adapter.name
            case .waiting: caption = "Automatic — waiting for Ethernet"
            case .ambiguous: caption = "Automatic — choose between connected ports"
            }
        }
        adapterPopup.item(at: 0)?.title = caption
        adapterPopup.toolTip = "Automatic selects one connected Ethernet port that is not serving another network. If multiple ports qualify, choose the PS5 port here."
    }

    func currentStatus() -> SharingStatus {
        SharingStatus((try? String(contentsOfFile: sessionPath + "/status", encoding: .utf8)) ?? "")
    }

    func update() {
        guard window != nil, statusItem != nil else { return }
        let state = currentStatus()
        let oldScript = FileManager.default.fileExists(atPath: "/var/run/codex-ps5-sharing.lock")
        let cleanupIssue = state.phase == "error"
        let running = state.requested
        updateAdapterCaption(state)
        let available = manualAdapterMAC == nil || list.contains { $0.mac == manualAdapterMAC && !$0.occupied }
        let canStart = !busy && !running && available
        startButton.isHidden = running || cleanupIssue
        stopButton.isHidden = !startButton.isHidden
        startButton.keyEquivalent = startButton.isHidden ? "" : "\r"
        stopButton.keyEquivalent = stopButton.isHidden ? "" : "\r"
        startButton.isEnabled = canStart
        stopButton.isEnabled = !busy && (running || cleanupIssue)
        adapterPopup.isEnabled = !busy && !running
        refreshButton.isEnabled = !busy && !running
        if busy {
            statusLabel.stringValue = busyAction == "stop" ? "Stopping sharing…" : "Starting sharing…"
            detailLabel.stringValue = settingUp ? "Approve the one-time service setup in the macOS prompt." : "Applying the change to your sharing service…"
            statusLabel.textColor = .secondaryLabelColor
        } else if oldScript && !running {
            statusLabel.stringValue = "Previous sharing script is running"
            detailLabel.stringValue = "One-time switch: press Return in the old script’s Terminal window, then click Start Sharing here. Your PS5 settings stay the same."
            statusLabel.textColor = .systemOrange
        } else if running && !state.fresh {
            statusLabel.stringValue = "Waiting for the sharing service"
            detailLabel.stringValue = "The service may be restarting. If this persists, use Stop, then Start, or inspect Diagnostics."
            statusLabel.textColor = .systemOrange
        } else {
            switch state.phase {
            case "ready" where running:
                statusLabel.stringValue = "Sharing is on"; statusLabel.textColor = .systemGreen
            case let phase where running && ["waiting", "starting", "retrying"].contains(phase):
                statusLabel.stringValue = "Waiting to share"; statusLabel.textColor = .systemOrange
            case "error":
                statusLabel.stringValue = "Needs attention"; statusLabel.textColor = .systemRed
            default:
                statusLabel.stringValue = "Sharing is off"; statusLabel.textColor = .secondaryLabelColor
            }
            if state.phase == "ready" && running {
                detailLabel.stringValue = "Your Mac is sharing its Wi-Fi connection with your PS5."
            } else if !running && state.phase != "error" {
                if manualAdapterMAC == nil {
                    switch automaticSelection() {
                    case .selected(let adapter): detailLabel.stringValue = "Ready to share through " + adapter.name + "."
                    case .waiting: detailLabel.stringValue = "Connect the PS5 Ethernet cable. Automatic selection will follow the connection."
                    case .ambiguous: detailLabel.stringValue = "More than one Ethernet port is connected. Choose the PS5 port below."
                    }
                } else { detailLabel.stringValue = "Using your selected Ethernet adapter. Choose Automatic to follow the connected port." }
            } else { detailLabel.stringValue = state.message }
        }
        let indicator: LinkIndicator = busy ? .working : (cleanupIssue ? .error : ((oldScript || running) ? (running && state.phase == "ready" && state.fresh ? .active : .waiting) : .off))
        statusLabel.textColor = .labelColor
        if indicator != lastIndicator {
            statusItem.button?.image = coloredSymbol("gamecontroller", color: indicator.color, size: 22)
            statusDot.image = coloredSymbol("circle.fill", color: indicator.color, size: 10)
            lastIndicator = indicator
        }
        statusItem.button?.setAccessibilityValue(statusLabel.stringValue)
        statusItem.button?.toolTip = statusLabel.stringValue
        panelStatus.title = statusLabel.stringValue
        panelStatus.toolTip = detailLabel.stringValue
        graph.inactiveMessage = statusLabel.stringValue
        let actionTitle = startButton.isHidden ? "Stop Sharing" : "Start Sharing"
        if panelAction.title != actionTitle { panelAction.title = actionTitle }
        panelAction.isEnabled = startButton.isHidden ? stopButton.isEnabled : startButton.isEnabled
        graph.active = running && state.phase == "ready" && state.fresh
        if running && state.phase == "ready" && state.fresh, !state.lan.isEmpty {
            let info = linkInfo(state.lan)
            let now = ProcessInfo.processInfo.systemUptime
            if let sent = info.sent, let received = info.received {
                if let last = lastCounters, last.name == state.lan, now > last.time {
                    if now - last.time < 1 { configureSampling(); return }
                    let elapsed = now - last.time
                    let tx = Double(sent &- last.sent) / elapsed / 1_000_000
                    let rx = Double(received &- last.received) / elapsed / 1_000_000
                    // Ignore interface resets and long sleeps rather than showing a false burst.
                    if elapsed < 10 && tx < 1250 && rx < 1250 {
                        setRates(tx, rx)
                    } else { setRates() }
                }
                lastCounters = (state.lan, sent, received, now)
            }
        } else {
            lastCounters = nil
            setRates()
        }
        if lastPhase != state.phase {
            NSAccessibility.post(element: statusLabel, notification: .valueChanged)
            lastPhase = state.phase
        }
        configureSampling()
    }

    @objc func startSharing() {
        guard !busy else { return }
        if FileManager.default.fileExists(atPath: "/var/run/codex-ps5-sharing.lock") {
            alert("Switch from the old script", "Press Return in the old sharing script’s Terminal window first. Then click Start Sharing in this app. The PS5’s IP settings stay unchanged.")
            return
        }
        // Rescan immediately before starting; a saved interface number is never trusted.
        refreshAdapters()
        if let mac = manualAdapterMAC {
            guard let adapter = list.first(where: { $0.mac == mac }), !adapter.occupied else {
                alert("Adapter unavailable", "Reconnect your selected adapter, or choose Automatic to use the connected Ethernet port."); return
            }
            authorize("start", argument: adapter.bsd)
        } else {
            if automaticSelection() == .ambiguous {
                alert("Choose the PS5 connection", "Multiple Ethernet ports are connected. Select the one connected to the PS5, then start sharing."); return
            }
            authorize("start", argument: "auto")
        }
    }
    @objc func stopSharing() { guard !busy else { return }; authorize("stop") }

    func setupService(_ operation: String = "install") throws {
        guard let installer = Bundle.main.path(forResource: "install-service", ofType: "sh") else {
            throw ControlFailure.rejected("The app is incomplete. Copy the complete app bundle.")
        }
        let command = "/bin/bash " + shellQuote(installer) + " " + shellQuote(operation) + " " + String(getuid())
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", "do shell script " + appleQuote(command) + " with administrator privileges"]
        let pipe = Pipe(); process.standardOutput = pipe; process.standardError = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        if process.terminationStatus != 0 { throw ControlFailure.rejected(String(decoding: data, as: UTF8.self)) }
    }

    func authorize(_ action: String, argument: String? = nil) {
        quickMenu.cancelTracking()
        busyAction = action; busy = true; update()
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let ready = (try? requestControl("ping"))?.ok == true
                if !ready {
                    DispatchQueue.main.sync { self.settingUp = true; self.update() }
                    try self.setupService()
                    DispatchQueue.main.sync { self.settingUp = false; self.update() }
                }
                let reply = try requestControl(action, adapter: argument)
                guard reply.ok else { throw ControlFailure.rejected(reply.message) }
                DispatchQueue.main.async {
                    self.busy = false; self.settingUp = false; self.update()
                    if self.quitAfterStop { self.quitAfterStop = false; NSApp.terminate(nil) }
                }
            } catch {
                let message: String
                if case ControlFailure.rejected(let detail) = error { message = detail }
                else { message = "Couldn’t reach the sharing service. Try again, or open Diagnostics. " + error.localizedDescription }
                DispatchQueue.main.async {
                    self.busy = false; self.settingUp = false; self.quitAfterStop = false; self.update()
                    if !message.contains("(-128)") { self.alert("Couldn’t complete the request", message) }
                }
            }
        }
    }

    @objc func removeService() {
        guard !busy else { return }
        quickMenu.cancelTracking()
        let panel = NSAlert()
        panel.messageText = "Remove the background service?"
        panel.informativeText = "This stops sharing and removes its administrator-installed service. Starting again will require setup approval."
        panel.addButton(withTitle: "Remove"); panel.addButton(withTitle: "Cancel")
        guard panel.runModal() == .alertFirstButtonReturn else { return }
        busy = true; busyAction = "stop"; settingUp = true; update()
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try self.setupService("uninstall")
                DispatchQueue.main.async { self.busy = false; self.settingUp = false; self.update() }
            } catch {
                DispatchQueue.main.async {
                    self.busy = false; self.settingUp = false; self.update()
                    self.alert("Couldn’t remove the service", "The macOS request was cancelled or failed. You can try again from the app menu.")
                }
            }
        }
    }

    @objc func copySettings() {
        copiedButton.title = "Copied ✓"
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.copiedButton.title = "Copy settings" }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString("PS5 → Settings → Network → Settings → Set Up Internet Connection → Wired LAN → Advanced Settings\nIP Address: Manual, 192.168.73.2\nSubnet Mask: 255.255.255.0\nDefault Gateway: 192.168.73.1\nDNS: Manual, 1.1.1.1 and 8.8.8.8\nMTU: Automatic\nProxy: Do Not Use", forType: .string)
    }
    @objc func openGuide() {
        if let path = Bundle.main.url(forResource: "Setup Guide", withExtension: "html") { NSWorkspace.shared.open(path) }
    }
    @objc func openDiagnostics() {
        let state = (try? String(contentsOfFile: sessionPath + "/status", encoding: .utf8)) ?? "No app session has started."
        let log = (try? String(contentsOfFile: sessionPath + "/worker.log", encoding: .utf8)) ?? "No worker log yet."
        let panel = NSAlert()
        panel.messageText = "PS5 Link diagnostics"
        panel.informativeText = "Local connection status and recent service messages. Nothing is sent anywhere."
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 560, height: 300))
        let text = NSTextView(frame: scroll.bounds)
        text.isEditable = false; text.isSelectable = true
        text.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        text.string = state + "\n\n" + log.suffix(16000)
        scroll.documentView = text; scroll.hasVerticalScroller = true
        text.autoresizingMask = [.width]
        panel.accessoryView = scroll; panel.addButton(withTitle: "Close")
        panel.runModal()
    }
    @objc func quitApp() { NSApp.terminate(nil) }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !busy else { return .terminateCancel }
        if currentStatus().requested {
            let panel = NSAlert()
            panel.messageText = "Stop sharing before quitting?"
            panel.informativeText = "You can also leave sharing running in the background. Reopen PS5 Link whenever you want to stop it. Sharing ends at the next Mac restart."
            panel.addButton(withTitle: "Stop Sharing and Quit")
            panel.addButton(withTitle: "Keep Sharing and Quit")
            panel.addButton(withTitle: "Cancel")
            let result = panel.runModal()
            if result == .alertFirstButtonReturn { quitAfterStop = true; stopSharing(); return .terminateCancel }
            if result == .alertSecondButtonReturn { return .terminateNow }
            return .terminateCancel
        }
        return .terminateNow
    }
    func alert(_ title: String, _ detail: String) {
        activateApp()
        let panel = NSAlert(); panel.messageText = title; panel.informativeText = detail
        panel.addButton(withTitle: "OK"); panel.runModal()
    }
}

// Explicit window/alert requests use AppKit's cooperative activation on modern macOS.
func activateApp() {
    if #available(macOS 14.0, *) { NSApp.activate() }
    else { NSApp.activate(ignoringOtherApps: true) }
}

@main
struct PS5LinkMain {
static func main() {
if CommandLine.arguments.count >= 3 && CommandLine.arguments[1] == "--control" {
    do {
        let reply = try requestControl(CommandLine.arguments[2], adapter: CommandLine.arguments.count > 3 ? CommandLine.arguments[3] : nil)
        print(reply.message); exit(reply.ok ? 0 : 1)
    } catch { print("Service unavailable: \(error)"); exit(1) }
} else if CommandLine.arguments.contains("--self-test") {
    let status = SharingStatus("phase=ready\nmessage=Sharing = active\nlan=en12\nwifi=en0\nupdated=123\n")
    precondition(status.phase == "ready" && status.lan == "en12" && status.message == "Sharing = active")
    precondition(shellQuote("friend's app") == "'friend'\\''s app'")
    precondition(SharingStatus("broken").phase == "stopped")
    precondition((UInt32(5) &- UInt32.max) == 6)
    precondition(trafficRate(nil) == "—" && trafficRate(0.083) == "83 KB/s" && trafficRate(1.5) == "1.50 MB/s")
    precondition(validControlRequest(ControlRequest(action: "start", adapter: "en7")))
    precondition(validControlRequest(ControlRequest(action: "start", adapter: "auto")))
    precondition(!validControlRequest(ControlRequest(action: "start", adapter: "en7;id")))
    precondition(!validControlRequest(ControlRequest(action: "stop", adapter: "en7")))
    precondition(!validControlRequest(ControlRequest(action: "install", adapter: nil)))
    let history = TrafficGraph()
    for n in 0..<100 { history.append(download: Double(n), upload: 0.1) }
    precondition(history.samples.count == 61)
    history.clear(); precondition(history.samples.isEmpty)
    print("PASS: status parsing, quoting, rollover, speed units, bounded graph history and reset")
} else {
    let app = NSApplication.shared
    do {
        guard try claimUIInstance() else { exit(0) }
    } catch {
        let panel = NSAlert()
        panel.messageText = "Couldn’t open PS5 Link"
        panel.informativeText = "The single-instance check failed: \(error.localizedDescription). Sharing already running in the background is unaffected."
        panel.runModal()
        exit(1)
    }
    app.setActivationPolicy(.regular)
    let delegate = AppDelegate()
    app.delegate = delegate
    app.run()
}

}
}
