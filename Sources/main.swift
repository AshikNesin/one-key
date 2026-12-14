import AppKit
import ApplicationServices
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let remapper = KeyRemapper()
    private let hyper = HyperKey.shared
    private let defaults = UserDefaults.standard
    private var statusItem: NSStatusItem!
    private var permissionTimer: Timer?
    private var signalSources: [DispatchSourceSignal] = []

    private var enabled: Bool {
        get { defaults.object(forKey: "enabled") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "enabled") }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        hyper.escapeOnTap = defaults.bool(forKey: "escapeOnTap")

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            let image = NSImage(systemSymbolName: "capslock.fill", accessibilityDescription: "OneKey")
            image?.isTemplate = true
            button.image = image
        }
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(didWake), name: NSWorkspace.didWakeNotification, object: nil)

        // Restore the user's key mapping on `kill`/Ctrl-C too, not only on Quit.
        for sig in [SIGTERM, SIGINT, SIGHUP] {
            signal(sig, SIG_IGN)
            let src = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            src.setEventHandler { NSApp.terminate(nil) }
            src.resume()
            signalSources.append(src)
        }

        if enabled { startWhenTrusted(prompt: true) }
    }

    func applicationWillTerminate(_ notification: Notification) {
        hyper.stop()
        remapper.deactivate()
    }

    // MARK: Engine

    private func startWhenTrusted(prompt: Bool) {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: prompt] as CFDictionary
        if AXIsProcessTrustedWithOptions(options), hyper.start() {
            permissionTimer?.invalidate()
            permissionTimer = nil
            remapper.activate() // only remap once the tap is live, so Caps Lock is never "dead"
            return
        }
        guard permissionTimer == nil else { return }
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            guard let self, self.enabled else { return }
            if AXIsProcessTrusted() { self.startWhenTrusted(prompt: false) }
        }
    }

    private func stopEngine() {
        permissionTimer?.invalidate()
        permissionTimer = nil
        hyper.stop()
        remapper.deactivate()
    }

    @objc private func didWake() {
        remapper.reapplySoon()
    }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        let status: String
        if !enabled { status = "Disabled" }
        else if hyper.isRunning { status = "Caps Lock → ⌃⌥⌘⇧" }
        else { status = "Waiting for Accessibility permission" }
        menu.addItem(withTitle: status, action: nil, keyEquivalent: "").isEnabled = false

        if enabled && !hyper.isRunning {
            menu.addItem(item("Open Accessibility Settings…", #selector(openAccessibility)))
        }
        menu.addItem(.separator())
        menu.addItem(item("Enabled", #selector(toggleEnabled), on: enabled))
        menu.addItem(item("Quick Press Sends Escape", #selector(toggleEscape), on: hyper.escapeOnTap))
        menu.addItem(item("Launch at Login", #selector(toggleLogin),
                          on: SMAppService.mainApp.status == .enabled))
        menu.addItem(.separator())
        menu.addItem(item("Quit OneKey", #selector(NSApplication.terminate(_:)), key: "q", target: NSApp))
    }

    private func item(_ title: String, _ action: Selector, on: Bool? = nil,
                      key: String = "", target: AnyObject? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = target ?? self
        if let on { item.state = on ? .on : .off }
        return item
    }

    @objc private func toggleEnabled() {
        enabled.toggle()
        if enabled { startWhenTrusted(prompt: true) } else { stopEngine() }
    }

    @objc private func toggleEscape() {
        hyper.escapeOnTap.toggle()
        defaults.set(hyper.escapeOnTap, forKey: "escapeOnTap")
    }

    @objc private func toggleLogin() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled { try service.unregister() } else { try service.register() }
        } catch {
            let alert = NSAlert(error: error)
            alert.runModal()
        }
    }

    @objc private func openAccessibility() {
        let url = "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        NSWorkspace.shared.open(URL(string: url)!)
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
