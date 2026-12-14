<img src="assets/icon.svg" width="64" height="64" alt="">

# OneKey

A tiny, open-source macOS app that turns **Caps Lock** into a **Hyper key** (`⌃⌥⌘⇧`).
It's a minimal alternative to [Hyperkey](https://hyperkey.app/).

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/settings-dark.png">
  <img src="assets/settings-light.png" width="452" alt="OneKey settings window: “Caps Lock is now ⌃⌥⌘⇧”, with checkboxes for Enable OneKey and Quick press of Caps Lock sends Escape">
</picture>

- **~2–3 MB of memory** while running: the background engine never loads any UI code
- ~200 KB universal binary (Apple Silicon + Intel), no dependencies, no Xcode project
- No menu bar icon; open the app to change settings, and that window exits when closed
- Starts at login and is restarted automatically if it ever crashes
- Optional: a quick press of Caps Lock sends `Escape`
- Leaves your other `hidutil` key mappings alone and restores them when it stops

## Install

Requires macOS 13+ and the Xcode Command Line Tools (`xcode-select --install`).

```sh
make install          # builds build/OneKey.app and copies it to /Applications
open /Applications/OneKey.app
```

The first time you open it, OneKey turns itself on and macOS asks for **Accessibility**
permission (System Settings → Privacy & Security → Accessibility). Turn on OneKey; it starts
working within a couple of seconds, with no relaunch needed. macOS may also show a
notification that OneKey added a background item; that's the engine.

> By default the app is ad-hoc signed, so macOS ties the permission to that exact build and
> asks again after every rebuild. To avoid this, sign with your own certificate by putting
> `SIGN_ID := <identity or SHA-1>` in a `local.mk` file (gitignored). List your identities with
> `security find-identity -v -p codesigning`.

## Settings

Open OneKey from Applications at any time:

| Setting | What it does |
| --- | --- |
| Enable OneKey | Runs the background engine now and at every login. Off restores normal Caps Lock. |
| Quick press of Caps Lock sends Escape | Tap Caps Lock alone (under 1 s) to send `Escape` |

Closing the window only closes the settings; the Hyper key keeps working.

## How it works

One binary plays two roles:

- **`OneKey --engine`**, the background engine. It's registered with `SMAppService` as a
  LaunchAgent (`Contents/Library/LaunchAgents/io.nesin.OneKey.engine.plist`), so launchd
  starts it at login, restarts it after a crash, and runs it at interactive priority. It uses
  only CoreGraphics, IOKit and Foundation. Any AppKit UI would cost 12–20 MB; this costs ~2–3 MB.
- **`OneKey`**, the settings window you see when opening the app. It quits when closed.

The engine uses two layers, each picked to avoid the usual glitches:

1. **Caps Lock → F18 in the HID driver** (`hidutil`, `KeyRemapper.swift`).
   Remapping below the event system means macOS never sees a Caps Lock press: no toggle,
   no LED, no built-in Caps Lock delay, no stuck caps state. The mapping is re-applied
   whenever a keyboard is connected, and Caps Lock is switched off at startup so it can't get
   stuck on.
2. **F18 → `⌃⌥⌘⇧` in a `CGEventTap`** (`HyperKey.swift`).
   While F18 is held, every key and mouse-button event gets the four modifier flags added.
   OneKey also posts real modifier down/up events, so shortcut recorders and apps that watch
   modifier state see Hyper too. If macOS ever turns the tap off (timeouts, secure input),
   it's re-enabled immediately and any held modifiers are released, so nothing stays stuck.

Caps Lock is remapped only while the event tap is live. If Accessibility permission is
revoked, the engine notices within a couple of seconds and restores normal Caps Lock, so the
key never goes dead. When the engine stops (disabled, logout, `kill`), your original key
mapping comes back.

## Build commands

```sh
make            # build build/OneKey.app
make run        # build and open the settings window
make install    # install to /Applications and restart the engine on the new build
make clean
```

## Troubleshooting

- **Caps Lock does nothing:** open OneKey; the window says what's missing (Accessibility
  permission or Login Items approval) and has a button to fix it.
- **Check the engine:** `launchctl print gui/$(id -u)/io.nesin.OneKey.engine`
- **Reset the mapping manually:** `hidutil property --set '{"UserKeyMapping":[]}'`
  (this also clears any other hidutil mappings you have).

## License

MIT
