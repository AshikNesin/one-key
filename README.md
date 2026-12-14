<img src="assets/icon.svg" width="64" height="64" alt="">

# OneKey

A tiny, open-source macOS menu bar app that turns **Caps Lock** into a **Hyper key** (`⌃⌥⌘⇧`).
It's a minimal alternative to [Hyperkey](https://hyperkey.app/).

- ~200 KB universal binary (Apple Silicon + Intel), no dependencies, no Xcode project
- Idle CPU is zero: it only wakes up when you press a key or a mouse button
- Optional: a quick press of Caps Lock sends `Escape`
- Launch at login
- Leaves your other `hidutil` key mappings alone and restores them when it quits

## Install

Requires macOS 13+ and the Xcode Command Line Tools (`xcode-select --install`).

```sh
make install          # builds build/OneKey.app and copies it to /Applications
open /Applications/OneKey.app
```

On first launch macOS asks for **Accessibility** permission
(System Settings → Privacy & Security → Accessibility). Turn on OneKey; it starts working
within a second, no relaunch needed.

> The default build is ad-hoc signed, so macOS ties the permission to that exact build.
> After rebuilding, remove OneKey from the Accessibility list and add it again. To avoid this,
> sign with your own certificate: `make install SIGN_ID="Apple Development: you@example.com"`.

## Menu

| Item | What it does |
| --- | --- |
| Enabled | Turn the Hyper key on/off (off restores normal Caps Lock) |
| Quick Press Sends Escape | Tap Caps Lock alone (under 1 s) to send `Escape` |
| Launch at Login | Start OneKey when you log in |

## How it works

Two layers, each picked to avoid the usual glitches:

1. **Caps Lock → F18 in the HID driver** (`hidutil`, `KeyRemapper.swift`).
   Remapping below the event system means macOS never sees a Caps Lock press: no toggle,
   no LED, no built-in Caps Lock delay, no stuck caps state. The mapping is re-applied after
   sleep and whenever a keyboard is plugged in, and Caps Lock is switched off at startup so
   it can't get stuck on.
2. **F18 → `⌃⌥⌘⇧` in a `CGEventTap`** (`HyperKey.swift`).
   While F18 is held, every key and mouse-button event gets the four modifier flags added.
   OneKey also posts real modifier down/up events, so shortcut recorders and apps that watch
   modifier state see Hyper too. If macOS ever turns the tap off (timeouts, secure input),
   it's re-enabled immediately and any held modifiers are released, so nothing stays stuck.

The remap is applied only once the event tap is running, so Caps Lock is never left "dead".
When OneKey quits (menu, `kill`, logout), the original key mapping comes back.

## Build commands

```sh
make            # build build/OneKey.app
make run        # build and launch
make install    # copy to /Applications
make clean
```

## Troubleshooting

- **Caps Lock does nothing:** check that OneKey is enabled in Accessibility settings (see the
  rebuild note above).
- **Reset the mapping manually:** `hidutil property --set '{"UserKeyMapping":[]}'`
  (this also clears any other hidutil mappings you have).

## License

MIT
