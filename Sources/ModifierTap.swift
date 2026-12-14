import CoreGraphics
import Foundation

/// Turns F18 (what Caps Lock is remapped to at the HID level) into a Hyper key:
/// while it is held, every key and mouse-button event gets ⌃⌥⌘⇧ added.
///
/// Everything runs on the main run loop inside a single CGEventTap callback, so
/// there is no locking and no allocation on the hot path besides the events we post.
final class ModifierTap {
    static let shared = ModifierTap()

    /// macOS virtual key code for F18 (kVK_F18).
    static let triggerKeyCode: Int64 = 0x4F
    private static let escapeKeyCode: CGKeyCode = 0x35

    /// Tag written into events we synthesize so our own tap ignores them.
    private static let marker: Int64 = 0x4F4E_454B // "ONEK"

    /// The four modifiers, in press order. Device-dependent "left" bits are included
    /// so apps that inspect left/right modifier state see a consistent picture.
    private static let modifiers: [(keyCode: CGKeyCode, flags: CGEventFlags)] = [
        (0x3B, CGEventFlags(rawValue: CGEventFlags.maskControl.rawValue | 0x01)),   // left ⌃
        (0x3A, CGEventFlags(rawValue: CGEventFlags.maskAlternate.rawValue | 0x20)), // left ⌥
        (0x37, CGEventFlags(rawValue: CGEventFlags.maskCommand.rawValue | 0x08)),   // left ⌘
        (0x38, CGEventFlags(rawValue: CGEventFlags.maskShift.rawValue | 0x02)),     // left ⇧
    ]
    private static let hyperFlags = modifiers.reduce(CGEventFlags()) { $0.union($1.flags) }

    /// Max hold time for a "tap" to count as Escape (same default as Karabiner's to_if_alone).
    private static let tapTimeoutNs: UInt64 = 1_000_000_000

    var escapeOnTap = false

    private var tap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var isDown = false
    private var usedAsModifier = false
    private var downAt: UInt64 = 0

    var isRunning: Bool { tap != nil }

    // MARK: Lifecycle

    /// Installs the event tap. Returns false if Accessibility permission is missing.
    func start() -> Bool {
        if tap != nil { return true }

        var mask: CGEventMask = 0
        for type: CGEventType in [.keyDown, .keyUp, .flagsChanged,
                                  .leftMouseDown, .leftMouseUp,
                                  .rightMouseDown, .rightMouseUp,
                                  .otherMouseDown, .otherMouseUp] {
            mask |= 1 << CGEventMask(type.rawValue)
        }

        guard let port = CGEvent.tapCreate(
            tap: .cghidEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: { proxy, type, event, _ in
                ModifierTap.shared.handle(proxy: proxy, type: type, event: event)
            },
            userInfo: nil
        ) else { return false }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        tap = port
        runLoopSource = source
        return true
    }

    func stop() {
        releaseIfHeld(proxy: nil, base: currentPhysicalFlags())
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        if let runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        }
        tap = nil
        runLoopSource = nil
    }

    // MARK: Event handling

    private func handle(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        // The system disables taps that are slow or when secure input toggles; turn it back on
        // and make sure no modifier is left stuck if we missed the key-up meanwhile.
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            if isDown && !CGEventSource.keyState(.hidSystemState, key: CGKeyCode(Self.triggerKeyCode)) {
                releaseIfHeld(proxy: nil, base: currentPhysicalFlags())
            }
            return Unmanaged.passUnretained(event)
        }

        if event.getIntegerValueField(.eventSourceUserData) == Self.marker {
            return Unmanaged.passUnretained(event)
        }

        if (type == .keyDown || type == .keyUp),
           event.getIntegerValueField(.keyboardEventKeycode) == Self.triggerKeyCode {
            if type == .keyDown {
                // Swallow auto-repeat; only the first press matters.
                if !isDown {
                    isDown = true
                    usedAsModifier = false
                    downAt = DispatchTime.now().uptimeNanoseconds
                    postModifiers(down: true, base: event.flags, proxy: proxy)
                }
            } else if isDown {
                let wasTap = !usedAsModifier
                    && DispatchTime.now().uptimeNanoseconds - downAt < Self.tapTimeoutNs
                releaseIfHeld(proxy: proxy, base: event.flags)
                if escapeOnTap && wasTap {
                    postKey(Self.escapeKeyCode, flags: event.flags, proxy: proxy)
                }
            }
            return nil
        }

        if isDown {
            event.flags.formUnion(Self.hyperFlags)
            if type != .keyUp && type != .flagsChanged && !type.isMouseUp {
                usedAsModifier = true
            }
        }
        return Unmanaged.passUnretained(event)
    }

    private func releaseIfHeld(proxy: CGEventTapProxy?, base: CGEventFlags) {
        guard isDown else { return }
        isDown = false
        postModifiers(down: false, base: base, proxy: proxy)
    }

    /// Emits flagsChanged events for each modifier so apps that track modifier
    /// state (shortcut recorders, menus, etc.) see ⌃⌥⌘⇧ go down / up.
    private func postModifiers(down: Bool, base: CGEventFlags, proxy: CGEventTapProxy?) {
        // `base` holds whatever modifiers are physically down, so those stay set throughout.
        var flags = down ? base : base.union(Self.hyperFlags)
        let sequence = down ? Self.modifiers : Self.modifiers.reversed()
        for mod in sequence {
            if down { flags.formUnion(mod.flags) } else { flags = flags.subtracting(mod.flags).union(base) }
            guard let e = CGEvent(keyboardEventSource: nil, virtualKey: mod.keyCode, keyDown: down) else { continue }
            e.type = .flagsChanged
            e.flags = flags
            post(e, proxy: proxy)
        }
    }

    private func postKey(_ keyCode: CGKeyCode, flags: CGEventFlags, proxy: CGEventTapProxy?) {
        for down in [true, false] {
            guard let e = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: down) else { continue }
            e.flags = flags
            post(e, proxy: proxy)
        }
    }

    private func post(_ event: CGEvent, proxy: CGEventTapProxy?) {
        event.setIntegerValueField(.eventSourceUserData, value: Self.marker)
        if let proxy {
            event.tapPostEvent(proxy)
        } else {
            event.post(tap: .cghidEventTap)
        }
    }

    private func currentPhysicalFlags() -> CGEventFlags {
        CGEventSource.flagsState(.hidSystemState)
    }
}

private extension CGEventType {
    var isMouseUp: Bool {
        self == .leftMouseUp || self == .rightMouseUp || self == .otherMouseUp
    }
}
