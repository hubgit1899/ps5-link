import Cocoa

final class SetupGuideController: NSWindowController {
    private let settings: [(name: String, value: String)] = [
        ("IP Address Settings", "Manual"),
        ("IP Address", "192.168.73.2"),
        ("Subnet Mask", "255.255.255.0"),
        ("Default Gateway", "192.168.73.1"),
        ("DNS Settings", "Manual"),
        ("Primary DNS", "1.1.1.1"),
        ("Secondary DNS", "8.8.8.8"),
        ("MTU Settings", "Automatic"),
        ("Proxy Server", "Do Not Use")
    ]
    private let steps = NSStackView()
    private let troubleshooting = NSStackView()
    private let copyFeedback = NSTextField(labelWithString: "")

    init() {
        super.init(window: nil)
        buildWindow()
    }

    required init?(coder: NSCoder) {
        fatalError("SetupGuideController is created programmatically")
    }

    private func buildWindow() {
        let initialSize = NSRect(x: 0, y: 0, width: 480, height: 620)
        let guide = NSWindow(
            contentRect: initialSize,
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        guide.title = "PS5 Link Setup"
        guide.contentMinSize = NSSize(width: 420, height: 320)
        guide.isReleasedWhenClosed = false

        let scroll = NSScrollView(frame: initialSize)
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        guide.contentView = scroll

        let document = FlippedView()
        document.translatesAutoresizingMaskIntoConstraints = false
        scroll.documentView = document
        steps.orientation = .vertical
        steps.alignment = .leading
        steps.spacing = 8
        steps.detachesHiddenViews = true
        steps.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(steps)
        NSLayoutConstraint.activate([
            document.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor),
            document.topAnchor.constraint(equalTo: scroll.contentView.topAnchor),
            document.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
            steps.leadingAnchor.constraint(equalTo: document.leadingAnchor, constant: 24),
            steps.trailingAnchor.constraint(equalTo: document.trailingAnchor, constant: -24),
            steps.topAnchor.constraint(equalTo: document.topAnchor, constant: 18),
            steps.bottomAnchor.constraint(equalTo: document.bottomAnchor, constant: -18)
        ])

        addStep("1. Connect your Mac and PS5",
                "Connect the Mac to working Wi-Fi. Run an Ethernet cable directly from the PS5 to your Mac’s Ethernet port, USB adapter, or USB-C monitor hub.")
        addStep("2. Start sharing",
                "Turn on your PS5. Leave the Ethernet adapter on Automatic and click Start Sharing in PS5 Link. Approve the macOS prompt on first use or after an app update.")
        addStep("3. Configure Wired LAN on the PS5",
                "Open Settings → Network → Settings → Set Up Internet Connection. Select Set Up Wired LAN and open Advanced Settings. Enter these values, then connect.")

        let grid = NSGridView(views: settings.enumerated().map { index, setting -> [NSView] in
            let value = NSTextField(labelWithString: setting.value)
            value.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
            value.isSelectable = true
            guard setting.value.contains(".") else {
                return [NSTextField(labelWithString: setting.name), value, NSGridCell.emptyContentView]
            }
            let copy = NSButton(title: "Copy", target: self, action: #selector(copyValue(_:)))
            copy.controlSize = .small
            copy.bezelStyle = .rounded
            copy.tag = index
            copy.setAccessibilityLabel("Copy " + setting.name)
            return [NSTextField(labelWithString: setting.name), value, copy]
        })
        grid.rowSpacing = 4
        grid.columnSpacing = 12
        grid.yPlacement = .center
        grid.column(at: 0).xPlacement = .leading
        grid.column(at: 1).xPlacement = .leading
        steps.addArrangedSubview(grid)

        let copyAll = NSButton(title: "Copy All Settings", target: self, action: #selector(copySettings))
        copyAll.bezelStyle = .rounded
        copyFeedback.textColor = .secondaryLabelColor
        copyFeedback.font = .systemFont(ofSize: 11)
        let copyRow = NSStackView(views: [copyAll, copyFeedback])
        copyRow.alignment = .centerY
        steps.addArrangedSubview(copyRow)
        addStep("4. Test the connection",
                "On the PS5, open Network → Connection Status → Test Internet Connection. A successful internet test confirms the PS5 is online. Keep the Mac powered with its lid open during downloads.")

        let disclosure = NSButton(checkboxWithTitle: "Show troubleshooting", target: self,
                                  action: #selector(toggleTroubleshooting(_:)))
        steps.addArrangedSubview(disclosure)
        troubleshooting.orientation = .vertical
        troubleshooting.alignment = .leading
        troubleshooting.spacing = 8
        addText("Waiting for Ethernet? Check that the monitor’s USB connection is assigned to the Mac. If several ports are connected, select the one connected to the PS5.", to: troubleshooting)
        addText("Sharing is on but the PS5 is offline? Check the Mac’s Wi-Fi, the PS5’s manual IP and DNS settings, and whether a VPN has taken over the Mac’s internet route.", to: troubleshooting)
        addText("The screen can turn off. PS5 Link prevents idle system sleep while sharing. For a separate keep-awake session, Vorssaint offers an optional Keep Awake tool.", to: troubleshooting)
        addText("After a Mac restart, click Start Sharing again. NAT Type 3 can still allow downloads, while some online features depend on the upstream network.", to: troubleshooting)
        steps.addArrangedSubview(troubleshooting)
        troubleshooting.widthAnchor.constraint(equalTo: steps.widthAnchor).isActive = true
        troubleshooting.isHidden = true

        guide.center()
        window = guide
    }

    private func addStep(_ title: String, _ description: String) {
        if let previous = steps.arrangedSubviews.last {
            steps.setCustomSpacing(16, after: previous)
        }
        let heading = NSTextField(labelWithString: title)
        heading.font = .systemFont(ofSize: 14, weight: .semibold)
        steps.addArrangedSubview(heading)
        steps.setCustomSpacing(4, after: heading)
        addText(description, to: steps)
    }

    private func addText(_ text: String, to stack: NSStackView) {
        let label = NSTextField(wrappingLabelWithString: text)
        label.textColor = .secondaryLabelColor
        stack.addArrangedSubview(label)
        label.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
    }

    @objc private func toggleTroubleshooting(_ sender: NSButton) {
        troubleshooting.isHidden = sender.state != .on
        if !troubleshooting.isHidden {
            window?.contentView?.layoutSubtreeIfNeeded()
            troubleshooting.scrollToVisible(troubleshooting.bounds)
        }
    }

    @objc private func copyValue(_ sender: NSButton) {
        let setting = settings[sender.tag]
        copy(setting.value, feedback: "Copied " + setting.name.lowercased())
    }

    @objc private func copySettings() {
        copy(settings.map { "\($0.name): \($0.value)" }.joined(separator: "\n"),
             feedback: "Copied all settings")
    }

    private func copy(_ value: String, feedback: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        if pasteboard.setString(value, forType: .string) {
            copyFeedback.stringValue = feedback
            NSAccessibility.post(element: copyFeedback, notification: .valueChanged)
        }
    }
}

private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}
