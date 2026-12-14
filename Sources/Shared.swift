import Foundation

/// Names shared by the background engine and the settings window.
enum Shared {
    static let bundleID = "io.nesin.OruKey"
    /// LaunchAgent plist inside OruKey.app/Contents/Library/LaunchAgents.
    static let agentPlist = "io.nesin.OruKey.engine.plist"
    /// Darwin notification the settings window posts after changing a preference.
    static let settingsChanged = "io.nesin.OruKey.settingsChanged"
    static let engineFlag = "--engine"

    enum Key {
        static let escapeOnTap = "escapeOnTap"
        static let didFirstRun = "didFirstRun"
    }

    /// OruKey was previously called OneKey (io.nesin.OneKey).
    enum Legacy {
        static let bundleID = "io.nesin.OneKey"
        static let engineLabel = "io.nesin.OneKey.engine"

        /// Stops the old OneKey engine so two engines never fight over Caps Lock.
        /// SMAppService can't unregister another app's item, so this asks launchd directly.
        /// Returns true if an old engine was running.
        @discardableResult
        static func stopEngine() -> Bool {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/bin/launchctl")
            p.arguments = ["bootout", "gui/\(getuid())/\(engineLabel)"]
            p.standardOutput = FileHandle.nullDevice
            p.standardError = FileHandle.nullDevice
            do { try p.run() } catch { return false }
            p.waitUntilExit()
            return p.terminationStatus == 0
        }
    }
}
