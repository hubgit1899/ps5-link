import Foundation

@main struct AdapterSelectionTests {
    static func main() {
        func expect(_ value: @autoclosure () -> Bool, _ message: String = "Adapter selection regression") {
            guard value() else { fputs("FAIL: \(message)\n", stderr); exit(1) }
        }
        func adapter(_ bsd: String, _ mac: String, active: Bool = true, occupied: Bool = false) -> Adapter {
            Adapter(name: "USB Ethernet", bsd: bsd, mac: mac, active: active, occupied: occupied)
        }
        let stale = adapter("en3", "old", active: false)
        let monitor = adapter("en5", "monitor")
        expect(selectAdapter([stale, monitor], preferredMAC: "old") == .selected(monitor), "Inactive saved en3 must not override connected en5")
        expect(selectAdapter([stale], preferredMAC: "old") == .waiting)
        expect(selectAdapter([], preferredMAC: nil) == .waiting)
        let renumbered = adapter("en12", "monitor")
        expect(selectAdapter([renumbered], preferredMAC: "monitor") == .selected(renumbered))
        let other = adapter("en7", "other")
        expect(selectAdapter([monitor, other], preferredMAC: nil) == .ambiguous)
        expect(selectAdapter([monitor, other], preferredMAC: "monitor") == .selected(monitor))
        expect(selectAdapter([adapter("en5", "monitor", active: false), other], preferredMAC: "monitor") == .selected(other))
        expect(selectAdapter([adapter("en7", "lan", occupied: true), monitor], preferredMAC: "lan") == .selected(monitor))
        expect(selectAdapter([adapter("en7", "lan", occupied: true)], preferredMAC: nil) == .waiting)
        print("PASS: inactive saved port, hot-plug, renumbering, ambiguity, stable selection, replacement, and occupied LAN")
    }
}
