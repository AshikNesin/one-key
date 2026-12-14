import AppKit
import ApplicationServices
import ServiceManagement
import notify

/// The window shown when you open OruKey.app. It only edits settings and
/// starts/stops the background engine; quitting it doesn't affect the Hyper key.
final class SettingsWindow: NSObject, NSApplicationDelegate {
    private let agent = SMAppService.agent(plistName: Shared.agentPlist)
    private let defaults = UserDefaults.standard
    private var window: NSWindow!
    private let statusLabel = NSTextField(labelWithString: "")
    private let actionButton = NSButton(title: "", target: nil, action: nil)
    private let enableBox = NSButton(checkboxWithTitle: "Enable OruKey (runs in the background and at login)",
                                     target: nil, action: nil)
    private let escapeBox = NSButton(checkboxWithTitle: "Quick press of Caps Lock sends Escape",
                                     target: nil, action: nil)
    private var refreshTimer: Timer?
    private var buttonAction: (() -> Void)?

    static func run() -> Never {
        let app = NSApplication.shared
        let delegate = SettingsWindow()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
        exit(0)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Early builds registered the whole app as a login item; the engine replaces that.
        if SMAppService.mainApp.status == .enabled { try? SMAppService.mainApp.unregister() }

        // First launch: turn it on, so installing and opening the app is all it takes.
        if !defaults.bool(forKey: Shared.Key.didFirstRun) {
            defaults.set(true, forKey: Shared.Key.didFirstRun)
            // Carry over the Escape setting from OneKey, the app's previous name.
            if let old = UserDefaults(suiteName: Shared.Legacy.bundleID),
               old.object(forKey: Shared.Key.escapeOnTap) != nil {
                defaults.set(old.bool(forKey: Shared.Key.escapeOnTap), forKey: Shared.Key.escapeOnTap)
            }
            setEnabled(true)
        }
        // Stop a leftover OneKey engine (the new engine does this too when it starts).
        Shared.Legacy.stopEngine()

        buildMenu()
        buildWindow()
        refresh()
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.refresh() }

        if agent.status == .enabled && !AXIsProcessTrusted() {
            let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(options)
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    // MARK: UI

    private func buildWindow() {
        enableBox.target = self
        enableBox.action = #selector(toggleEnabled)
        escapeBox.target = self
        escapeBox.action = #selector(toggleEscape)
        escapeBox.state = defaults.bool(forKey: Shared.Key.escapeOnTap) ? .on : .off
        actionButton.target = self
        actionButton.action = #selector(runButtonAction)
        actionButton.bezelStyle = .rounded

        statusLabel.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .medium)
        let note = NSTextField(wrappingLabelWithString:
            "OruKey has no menu bar icon. Open it again from Applications to change these settings.")
        note.textColor = .secondaryLabelColor
        note.font = .systemFont(ofSize: NSFont.smallSystemFontSize)

        let footer = LinkButton(title: "Built by Nesin Technologies LLP",
                                url: URL(string: "https://nesin.io/orukey/")!)

        let stack = NSStackView(views: [statusLabel, actionButton, enableBox, escapeBox, note, footer])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
        stack.setCustomSpacing(16, after: actionButton)
        stack.setCustomSpacing(16, after: escapeBox)
        stack.setCustomSpacing(10, after: note)
        note.preferredMaxLayoutWidth = 340

        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 380, height: 10),
                          styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "OruKey"
        window.isReleasedWhenClosed = false
        window.contentView = stack
        window.center()
        window.makeKeyAndOrderFront(nil)
    }

    /// Hidden main menu so ⌘W / ⌘Q work.
    private func buildMenu() {
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        appMenu.addItem(withTitle: "Quit Settings", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let root = NSMenuItem()
        root.submenu = appMenu
        let main = NSMenu()
        main.addItem(root)
        NSApp.mainMenu = main
    }

    private func refresh() {
        let status = agent.status
        enableBox.state = (status == .enabled || status == .requiresApproval) ? .on : .off
        escapeBox.isEnabled = status == .enabled

        switch status {
        case .enabled where AXIsProcessTrusted():
            show("✓ Caps Lock is now ⌃⌥⌘⇧", button: nil)
        case .enabled:
            show("Needs Accessibility permission", button: ("Open Accessibility Settings…", {
                NSWorkspace.shared.open(URL(string:
                    "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
            }))
        case .requiresApproval:
            show("Allow OruKey under Login Items", button: ("Open Login Items…", {
                SMAppService.openSystemSettingsLoginItems()
            }))
        default:
            show("Off: Caps Lock works normally", button: nil)
        }
    }

    private func show(_ text: String, button: (String, () -> Void)?) {
        statusLabel.stringValue = text
        actionButton.isHidden = button == nil
        actionButton.title = button?.0 ?? ""
        buttonAction = button?.1
    }

    // MARK: Actions

    @objc private func runButtonAction() { buttonAction?() }

    @objc private func toggleEnabled() {
        setEnabled(enableBox.state == .on)
        refresh()
    }

    @objc private func toggleEscape() {
        defaults.set(escapeBox.state == .on, forKey: Shared.Key.escapeOnTap)
        defaults.synchronize()
        notify_post(Shared.settingsChanged)
    }

    private func setEnabled(_ on: Bool) {
        do {
            if on { try agent.register() } else { try agent.unregister() }
        } catch {
            NSAlert(error: error).runModal()
        }
    }
}

/// Small secondary-coloured text link: pointing-hand cursor and underline on hover.
private final class LinkButton: NSButton {
    private let url: URL

    init(title: String, url: URL) {
        self.url = url
        super.init(frame: .zero)
        isBordered = false
        setButtonType(.momentaryChange)
        target = self
        action = #selector(openURL)
        toolTip = url.absoluteString
        setTitle(title, underlined: false)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    // Borderless buttons pad their title; align the text with the labels above.
    override var alignmentRectInsets: NSEdgeInsets { NSEdgeInsets(top: 0, left: 2.5, bottom: 0, right: 2.5) }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
    override func mouseEntered(with event: NSEvent) { setTitle(title, underlined: true) }
    override func mouseExited(with event: NSEvent) { setTitle(title, underlined: false) }

    private func setTitle(_ text: String, underlined: Bool) {
        attributedTitle = NSAttributedString(string: text, attributes: [
            .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
            .foregroundColor: NSColor.secondaryLabelColor,
            .underlineStyle: underlined ? NSUnderlineStyle.single.rawValue : 0,
        ])
    }

    @objc private func openURL() { NSWorkspace.shared.open(url) }
}
