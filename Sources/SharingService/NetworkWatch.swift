import Foundation
import SystemConfiguration
import Darwin

// macOS supplies link/address/route notifications. A one-minute fallback checks
// PF/forwarding changes that are not represented by SystemConfiguration events.
var pending: DispatchWorkItem?
func emitCheck() {
    let line = Array("check\n".utf8)
    let result = line.withUnsafeBytes { write(STDOUT_FILENO, $0.baseAddress, $0.count) }
    if result < 0 { exit(0) } // The worker closed the pipe.
}
func scheduleCheck() {
    pending?.cancel()
    let work = DispatchWorkItem { emitCheck() }
    pending = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
}

@main
struct NetworkWatchMain {
static func main() {
    if CommandLine.arguments.dropFirst().first == "--select-adapter" {
        let preferred = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : nil
        switch selectAdapter(ethernetAdapters(ownedMAC: preferred), preferredMAC: preferred) {
        case .selected(let adapter): print("\(adapter.bsd) \(adapter.mac)"); exit(0)
        case .waiting: exit(2)
        case .ambiguous: exit(3)
        }
    }
signal(SIGPIPE, SIG_IGN)
guard let store = SCDynamicStoreCreate(nil, "PS5 Link Network Watch" as CFString, { _, _, _ in scheduleCheck() }, nil),
      SCDynamicStoreSetNotificationKeys(store, nil, [
        "State:/Network/Global/IPv4",
        "State:/Network/Interface/.*/Link",
        "State:/Network/Interface/.*/IPv4",
        "State:/Network/Service/.*/IPv4",
        "Setup:/Network/.*"
      ] as CFArray),
      let source = SCDynamicStoreCreateRunLoopSource(nil, store, 0) else {
    fputs("Unable to subscribe to macOS network notifications.\n", stderr)
    exit(1)
}
CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
let timer = Timer(timeInterval: 60, repeats: true) { _ in emitCheck() }
timer.tolerance = 5
RunLoop.main.add(timer, forMode: .common)
emitCheck()
CFRunLoopRun()

}
}
