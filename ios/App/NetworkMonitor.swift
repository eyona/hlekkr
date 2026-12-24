import Foundation
import Network

/// Reports the current network to the core (SPEC.md §10): unmetered,
/// metered or none, with this device's addresses on it. A personal hotspot
/// and the low data mode count as mobile data.
final class NetworkMonitor {
    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "network")

    init(onChange: @escaping (_ kind: String, _ addresses: [String]) -> Void) {
        monitor.pathUpdateHandler = { path in
            let used = path.availableInterfaces.filter { path.usesInterfaceType($0.type) }.map(\.name)
            onChange(Self.kind(path), Self.addresses(of: Set(used)))
        }
    }

    func start() { monitor.start(queue: queue) }

    private static func kind(_ path: NWPath) -> String {
        guard path.status == .satisfied else { return "none" }
        return path.isExpensive || path.isConstrained ? "metered" : "unmetered"
    }

    static func addresses(of interfaces: Set<String>) -> [String] {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return [] }
        defer { freeifaddrs(list) }
        return sequence(first: list, next: { $0?.pointee.ifa_next }).compactMap { entry in
            guard let entry, interfaces.contains(String(cString: entry.pointee.ifa_name)),
                  let address = entry.pointee.ifa_addr else { return nil }
            return numeric(address)
        }
    }

    /// An address as text, nil for a link-local IPv6 one: it says nothing
    /// without its interface.
    static func numeric(_ address: UnsafePointer<sockaddr>) -> String? {
        let family = Int32(address.pointee.sa_family)
        guard family == AF_INET || family == AF_INET6 else { return nil }
        var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        guard getnameinfo(address, socklen_t(address.pointee.sa_len), &host, socklen_t(host.count),
                          nil, 0, NI_NUMERICHOST) == 0 else { return nil }
        let text = String(cString: host)
        return text.contains("%") ? nil : text
    }
}
