// One binary, two roles:
//   OruKey --engine   background Hyper key engine, started by launchd (no AppKit, ~2–3 MB)
//   OruKey            settings window, shown when you open OruKey.app; exits when closed
if CommandLine.arguments.contains(Shared.engineFlag) {
    Engine.run()
} else {
    SettingsWindow.run()
}
