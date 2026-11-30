import Foundation
import SystemConfiguration
import Darwin

struct Adapter: Equatable {
    let name: String
    let bsd: String
    let mac: String
    let active: Bool
    let occupied: Bool
}

enum AdapterSelection: Equatable {
    case selected(Adapter)
    case waiting
    case ambiguous
}

func selectAdapter(_ candidates: [Adapter], preferredMAC: String?) -> AdapterSelection {
    let connected = candidates.filter { $0.active && !$0.occupied }
    if let current = connected.first(where: { $0.mac == preferredMAC }) { return .selected(current) }
    if connected.count == 1 { return .selected(connected[0]) }
    return connected.isEmpty ? .waiting : .ambiguous
}

func ethernetAdapters(ownedMAC: String? = nil) -> [Adapter] {
    var addresses: [String: [String]] = [:]
    var first: UnsafeMutablePointer<ifaddrs>?
    if getifaddrs(&first) == 0 {
        var cursor = first
        while let current = cursor {
            let item = current.pointee
            if let address = item.ifa_addr, address.pointee.sa_family == UInt8(AF_INET) {
                let ip = UnsafeRawPointer(address).assumingMemoryBound(to: sockaddr_in.self).pointee.sin_addr
                var copy = ip
                var buffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
                if inet_ntop(AF_INET, &copy, &buffer, socklen_t(buffer.count)) != nil {
                    addresses[String(cString: item.ifa_name), default: []].append(String(cString: buffer))
                }
            }
            cursor = item.ifa_next
        }
        freeifaddrs(first)
    }
    guard let interfaces = SCNetworkInterfaceCopyAll() as? [SCNetworkInterface] else { return [] }
    var seen = Set<String>()
    var result: [Adapter] = []
    for interface in interfaces {
        guard let bsd = SCNetworkInterfaceGetBSDName(interface) as String?,
              bsd.range(of: "^en[0-9]+$", options: .regularExpression) != nil,
              SCNetworkInterfaceGetInterfaceType(interface) as String? == kSCNetworkInterfaceTypeEthernet as String,
              let mac = (SCNetworkInterfaceGetHardwareAddressString(interface) as String?)?.lowercased(),
              mac.range(of: "^([0-9a-f]{2}:){5}[0-9a-f]{2}$", options: .regularExpression) != nil,
              seen.insert(bsd).inserted else { continue }
        let name = (SCNetworkInterfaceGetLocalizedDisplayName(interface) as String?) ?? "Ethernet"
        if name.contains("Thunderbolt") || name.contains("iPhone") || name.contains("Pixel") { continue }
        let key = "State:/Network/Interface/\(bsd)/Link" as CFString
        let link = SCDynamicStoreCopyValue(nil, key) as? [String: Any]
        let active = (link?[kSCPropNetLinkActive as String] as? Bool) == true
        let occupied = (addresses[bsd] ?? []).contains { ip in
            !ip.hasPrefix("169.254.") && !(mac == ownedMAC && ip == "192.168.73.1")
        }
        result.append(Adapter(name: name, bsd: bsd, mac: mac, active: active, occupied: occupied))
    }
    return result.sorted { a, b in
        if a.active != b.active { return a.active }
        if a.name != b.name { return a.name < b.name }
        return a.bsd < b.bsd
    }
}

// One debounced OS subscription, not a polling loop or extra background process.
final class EthernetObserver {
    private var store: SCDynamicStore?
    private var pending: DispatchWorkItem?
    private let changed: () -> Void
    init?(changed: @escaping () -> Void) {
        self.changed = changed
        var context = SCDynamicStoreContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(), retain: nil, release: nil, copyDescription: nil)
        guard let store = SCDynamicStoreCreate(nil, "PS5 Link Adapter Selection" as CFString, { _, _, info in
            guard let info else { return }
            Unmanaged<EthernetObserver>.fromOpaque(info).takeUnretainedValue().schedule()
        }, &context), SCDynamicStoreSetNotificationKeys(store, nil, [
            "State:/Network/Interface/.*/Link", "State:/Network/Interface/.*/IPv4", "Setup:/Network/.*"
        ] as CFArray), SCDynamicStoreSetDispatchQueue(store, DispatchQueue.main) else { return nil }
        self.store = store
    }
    private func schedule() {
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.changed() }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }
    deinit {
        pending?.cancel()
        if let store { SCDynamicStoreSetDispatchQueue(store, nil) }
    }
}
