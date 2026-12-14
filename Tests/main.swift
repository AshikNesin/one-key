// Plain assertion tests (no XCTest needed, so they run with just the Command Line Tools).
// Run with `make test`.
import Foundation

var failures = 0
func check(_ ok: Bool, _ message: String, line: Int = #line) {
    if !ok { failures += 1; print("FAIL (line \(line)): \(message)") }
}

let capsLock: UInt64 = 0x7_0000_0039
let f18: UInt64 = 0x7_0000_006D
let escape: UInt64 = 0x7_0000_0029
let rightOption: UInt64 = 0x7_0000_00E6
let rightCommand: UInt64 = 0x7_0000_00E7

// Real `hidutil property --get UserKeyMapping` output from macOS 27: same mapping per service.
let fixtureURL = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .appendingPathComponent("fixtures/hidutil-get-per-service.txt")
let real = KeyRemapper.parseMappings(try String(contentsOf: fixtureURL, encoding: .utf8))
check(real.count == 1, "per-service output collapses to one mapping, got \(real.count)")
check(real.first?.src == capsLock && real.first?.dst == f18, "Caps Lock → F18 parsed")

// Two user mappings repeated across services, plus a service with no mapping.
let block = """
    1000005e1   UserKeyMapping   (
            {
            HIDKeyboardModifierMappingDst = \(f18);
            HIDKeyboardModifierMappingSrc = \(capsLock);
        },
            {
            HIDKeyboardModifierMappingDst = \(rightCommand);
            HIDKeyboardModifierMappingSrc = \(rightOption);
        }
    )

    """
let repeated = "RegistryID  Key                   Value\n"
    + String(repeating: block, count: 50)
    + "100000a78   UserKeyMapping   (null)\n"
let parsed = KeyRemapper.parseMappings(repeated)
check(parsed.count == 2, "50 services × 2 mappings collapse to 2, got \(parsed.count)")
check(parsed.map(\.src) == [capsLock, rightOption], "order of first occurrence is kept")

// The engine keeps everything except Caps Lock to restore later; that must not repeat either.
let restored = parsed.filter { $0.src != capsLock }
check(restored.count == 1 && restored[0].dst == rightCommand, "restore list has the user's mapping once")

// Empty or unset output.
check(KeyRemapper.parseMappings("").isEmpty, "empty output")
check(KeyRemapper.parseMappings("100000a78   UserKeyMapping   (null)\n").isEmpty, "(null) output")

// A later conflicting mapping for the same source key doesn't override the first.
let deduped = KeyRemapper.uniqueBySource([(capsLock, f18), (rightOption, rightCommand), (capsLock, escape)])
check(deduped.count == 2 && deduped[0].dst == f18, "first mapping per source wins")

if failures == 0 { print("All tests passed") } else { print("\(failures) test(s) failed"); exit(1) }
