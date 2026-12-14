import Foundation
import IOKit
import IOKit.hid

/// Remaps Caps Lock → F18 at the HID driver level using `hidutil`.
///
/// Doing it in the driver (instead of intercepting Caps Lock events) means the Caps Lock
/// toggle, its LED and Apple's built-in "Caps Lock delay" never come into play, so the key
/// responds instantly and never gets stuck in the wrong state.
///
/// Other UserKeyMapping entries the user already has are preserved and restored on exit.
final class KeyRemapper {
    private static let capsLock: UInt64 = 0x7_0000_0039
    private static let f18: UInt64 = 0x7_0000_006D

    private var original: [(src: UInt64, dst: UInt64)]?
    private var notifyPort: IONotificationPortRef?
    private var pendingReapply: DispatchWorkItem?
    private(set) var isActive = false

    func activate() {
        if original == nil {
            // Drop any stale Caps Lock entry (e.g. left behind by a crash) so restore is clean.
            original = Self.currentMappings().filter { $0.src != Self.capsLock }
        }
        isActive = true
        apply()
        Self.turnOffCapsLock()
        watchForKeyboards()
    }

    func deactivate() {
        isActive = false
        pendingReapply?.cancel()
        if let notifyPort {
            IONotificationPortDestroy(notifyPort)
            self.notifyPort = nil
        }
        Self.set(original ?? [])
    }

    /// Re-applies the mapping (cheap; used after wake / keyboard hot-plug as a safety net).
    func reapplySoon() {
        guard isActive else { return }
        pendingReapply?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.isActive else { return }
            self.apply()
        }
        pendingReapply = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    private func apply() {
        Self.set((original ?? []) + [(Self.capsLock, Self.f18)])
    }

    // MARK: hidutil

    private static func set(_ mappings: [(src: UInt64, dst: UInt64)]) {
        let items = uniqueBySource(mappings).map {
            "{\"HIDKeyboardModifierMappingSrc\":\($0.src),\"HIDKeyboardModifierMappingDst\":\($0.dst)}"
        }
        hidutil(["property", "--set", "{\"UserKeyMapping\":[\(items.joined(separator: ","))]}"])
    }

    private static func currentMappings() -> [(src: UInt64, dst: UInt64)] {
        parseMappings(hidutil(["property", "--get", "UserKeyMapping"]))
    }

    /// Parses `hidutil property --get UserKeyMapping`. Recent macOS prints the property once per
    /// HID service (often 100+ times), so each source key is kept once, first occurrence wins.
    static func parseMappings(_ output: String) -> [(src: UInt64, dst: UInt64)] {
        // Each mapping is an old-style plist dict; parse each `{ ... }` block.
        let all: [(src: UInt64, dst: UInt64)] = output.components(separatedBy: "{").dropFirst().compactMap { block in
            func value(_ key: String) -> UInt64? {
                guard let r = block.range(of: "\(key) = ") else { return nil }
                return UInt64(block[r.upperBound...].prefix { $0.isNumber })
            }
            guard let src = value("HIDKeyboardModifierMappingSrc"),
                  let dst = value("HIDKeyboardModifierMappingDst") else { return nil }
            return (src, dst)
        }
        return uniqueBySource(all)
    }

    static func uniqueBySource(_ mappings: [(src: UInt64, dst: UInt64)]) -> [(src: UInt64, dst: UInt64)] {
        var seen = Set<UInt64>()
        return mappings.filter { seen.insert($0.src).inserted }
    }

    @discardableResult
    private static func hidutil(_ args: [String]) -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/hidutil")
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return "" }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }

    // MARK: Caps Lock state

    /// If Caps Lock was on when we started, it could never be turned off again once remapped.
    private static func turnOffCapsLock() {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching(kIOHIDSystemClass))
        guard service != 0 else { return }
        defer { IOObjectRelease(service) }
        var connect: io_connect_t = 0
        guard IOServiceOpen(service, mach_task_self_, UInt32(kIOHIDParamConnectType), &connect) == KERN_SUCCESS else { return }
        defer { IOServiceClose(connect) }
        IOHIDSetModifierLockState(connect, Int32(kIOHIDCapsLockState), false)
    }

    // MARK: Keyboard hot-plug

    private func watchForKeyboards() {
        guard notifyPort == nil, let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
        notifyPort = port
        CFRunLoopAddSource(CFRunLoopGetMain(),
                           IONotificationPortGetRunLoopSource(port).takeUnretainedValue(),
                           .defaultMode)

        let matching = IOServiceMatching(kIOHIDDeviceKey) as NSMutableDictionary
        matching[kIOHIDPrimaryUsagePageKey] = kHIDPage_GenericDesktop
        matching[kIOHIDPrimaryUsageKey] = kHIDUsage_GD_Keyboard

        var iterator: io_iterator_t = 0
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        let result = IOServiceAddMatchingNotification(port, kIOFirstMatchNotification, matching, { refcon, iterator in
            KeyRemapper.drain(iterator)
            guard let refcon else { return }
            Unmanaged<KeyRemapper>.fromOpaque(refcon).takeUnretainedValue().reapplySoon()
        }, selfPtr, &iterator)
        if result == KERN_SUCCESS { Self.drain(iterator) } // arms the notification
    }

    private static func drain(_ iterator: io_iterator_t) {
        while case let obj = IOIteratorNext(iterator), obj != 0 { IOObjectRelease(obj) }
    }
}
