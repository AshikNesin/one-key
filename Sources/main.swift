// One binary, two roles:
//   OneKey --engine   background Hyper key engine, started by launchd (no AppKit, ~2–3 MB)
//   OneKey            settings window, shown when you open OneKey.app; exits when closed
if CommandLine.arguments.contains(Shared.engineFlag) {
    Engine.run()
} else {
    SettingsWindow.run()
}
