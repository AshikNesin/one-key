import ApplicationServices
import Foundation
import notify

/// The always-running part of OruKey, started by launchd as a LaunchAgent.
///
/// It deliberately never touches AppKit: no NSApplication, no windows, no menu bar item.
/// That keeps it at ~2–3 MB instead of the ~12–20 MB any AppKit UI costs.
enum Engine {
    private static let remapper = KeyRemapper()
    private static let modifierTap = ModifierTap.shared
    private static var keepAlive: [AnyObject] = []

    static func run() -> Never {
        // Upgrading from OneKey: stop its engine first. On exit it restores the key mapping it
        // saved, which would drop our Caps Lock remap, so re-apply ours once it's gone.
        if Shared.Legacy.stopEngine() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { remapper.reapplySoon() }
        }
        loadSettings()

        // The settings window pings us after changing a preference.
        var token: Int32 = 0
        notify_register_dispatch(Shared.settingsChanged, &token, .main) { _ in loadSettings() }

        // Start now if we can; otherwise this check picks it up once Accessibility is granted.
        // It also stops cleanly if permission is revoked, so Caps Lock is never left dead.
        startOrStop()
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now() + 2, repeating: 2, leeway: .seconds(1))
        timer.setEventHandler { startOrStop() }
        timer.resume()
        keepAlive.append(timer)

        // launchd sends SIGTERM when the agent is disabled, at logout and on upgrade.
        for sig in [SIGTERM, SIGINT, SIGHUP] {
            signal(sig, SIG_IGN)
            let src = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            src.setEventHandler {
                modifierTap.stop()
                remapper.deactivate()
                exit(0)
            }
            src.resume()
            keepAlive.append(src)
        }

        CFRunLoopRun()
        exit(0)
    }

    private static func startOrStop() {
        let trusted = AXIsProcessTrusted()
        if trusted && !modifierTap.isRunning {
            // Only remap once the tap is live, so Caps Lock never becomes a dead key.
            if modifierTap.start() { remapper.activate() }
        } else if !trusted && modifierTap.isRunning {
            modifierTap.stop()
            remapper.deactivate()
        }
    }

    private static func loadSettings() {
        CFPreferencesAppSynchronize(Shared.bundleID as CFString)
        modifierTap.escapeOnTap = UserDefaults.standard.bool(forKey: Shared.Key.escapeOnTap)
    }
}
