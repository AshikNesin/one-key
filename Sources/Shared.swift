/// Names shared by the background engine and the settings window.
enum Shared {
    static let bundleID = "io.nesin.OneKey"
    /// LaunchAgent plist inside OneKey.app/Contents/Library/LaunchAgents.
    static let agentPlist = "io.nesin.OneKey.engine.plist"
    /// Darwin notification the settings window posts after changing a preference.
    static let settingsChanged = "io.nesin.OneKey.settingsChanged"
    static let engineFlag = "--engine"

    enum Key {
        static let escapeOnTap = "escapeOnTap"
        static let didFirstRun = "didFirstRun"
    }
}
