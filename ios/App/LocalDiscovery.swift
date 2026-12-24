import dnssd
import Foundation

/// Finds the devices of the local network with Bonjour, and announces this
/// one: Go's own multicast needs an entitlement that Apple grants case by
/// case (D69). The records are those of core/discovery (docs/PROTOCOL.md):
/// the instance is named after the device ID, which its TXT record repeats.
///
/// Everything happens on `queue`; `found` is called there.
final class LocalDiscovery {
    typealias Found = (_ id: String, _ host: String, _ port: Int) -> Void

    private let service: String
    private let found: Found
    private let queue = DispatchQueue(label: "discovery")
    private var browser: DNSServiceRef?
    private var registration: DNSServiceRef?
    private var announced: Announcement?
    /// The searches under way, by instance: a name seen again starts anew.
    private var lookups: [String: Lookup] = [:]

    struct Announcement: Equatable {
        var id: String
        var port: Int
        /// The device whose pairing code this one is using: it calls back.
        var pairWith: String?
    }

    init(service: String, found: @escaping Found) {
        self.service = service
        self.found = found
    }

    deinit {
        browser.map(DNSServiceRefDeallocate)
        registration.map(DNSServiceRefDeallocate)
    }

    /// The first search has iOS ask the person for the local network.
    func start() {
        queue.async { [self] in
            guard browser == nil else { return }
            let me = Unmanaged.passUnretained(self).toOpaque()
            let status = DNSServiceBrowse(&browser, 0, 0, service, nil, { _, flags, interface, error, name, type, domain, context in
                guard LocalDiscovery.succeeded(error, "browse"), let name, let type, let domain, let context else { return }
                let me = Unmanaged<LocalDiscovery>.fromOpaque(context).takeUnretainedValue()
                let instance = String(cString: name)
                guard flags & kDNSServiceFlagsAdd != 0 else {
                    me.lookups[instance] = nil
                    return
                }
                me.lookups[instance] = Lookup(instance, String(cString: type), String(cString: domain), interface, me)
            }, me)
            browser = attach(browser, status, "browse")
        }
    }

    func stop() {
        queue.async { [self] in
            browser.map(DNSServiceRefDeallocate)
            browser = nil
            lookups = [:]
            withdraw()
        }
    }

    /// Announces this device, or no longer with nil.
    func announce(_ a: Announcement?) {
        queue.async { [self] in
            guard a != announced else { return }
            withdraw()
            guard let a, let port = UInt16(exactly: a.port) else { return }
            let label = Self.label(a.id)
            var txt = ["id=" + label, "v=1"]
            if let with = a.pairWith { txt.append("pair=" + Self.label(with)) }
            let record = Self.txt(txt)
            let status = DNSServiceRegister(&registration, UInt32(kDNSServiceFlagsNoAutoRename), 0, label, service, nil, nil,
                                            port.bigEndian, UInt16(record.count), record, { _, _, error, _, _, _, _ in
                                                _ = LocalDiscovery.succeeded(error, "announce")
                                            }, nil)
            registration = attach(registration, status, "announce")
            if registration != nil { announced = a }
        }
    }

    private func withdraw() {
        registration.map(DNSServiceRefDeallocate)
        registration = nil
        announced = nil
    }

    /// Has the answers delivered on `queue`; nil if the search did not start.
    private func attach(_ ref: DNSServiceRef?, _ status: DNSServiceErrorType, _ what: String) -> DNSServiceRef? {
        guard Self.succeeded(status, what), let ref else { return nil }
        DNSServiceSetDispatchQueue(ref, queue)
        return ref
    }

    /// Whether a step went well. The error says so in the log otherwise:
    /// -65570 is the person's refusal of the local network.
    private static func succeeded(_ error: DNSServiceErrorType, _ what: String) -> Bool {
        if error != kDNSServiceErr_NoError { NSLog("local discovery: %@: error %d", what, error) }
        return error == kDNSServiceErr_NoError
    }

    /// A device ID as a DNS label: without its dashes.
    static func label(_ id: String) -> String { id.replacingOccurrences(of: "-", with: "") }

    /// The bytes of a TXT record: each string after its length.
    static func txt(_ strings: [String]) -> [UInt8] {
        strings.flatMap { s in [UInt8(s.utf8.count)] + s.utf8 }
    }

    /// The device ID of an instance, if its name agrees: a TXT record cannot
    /// speak for another device.
    static func id(instance: String, txt: UnsafeBufferPointer<UInt8>) -> String? {
        var length: UInt8 = 0
        guard let value = TXTRecordGetValuePtr(UInt16(txt.count), txt.baseAddress, "id", &length) else { return nil }
        let id = String(decoding: UnsafeRawBufferPointer(start: value, count: Int(length)), as: UTF8.self)
        return !id.isEmpty && instance.lowercased().hasPrefix(id.lowercased()) ? id : nil
    }

    /// From an instance to its port and ID, then to its addresses. Ends the
    /// searches when it goes.
    private final class Lookup {
        private unowned let owner: LocalDiscovery
        private let instance: String
        private var resolver: DNSServiceRef?
        private var addresses: DNSServiceRef?
        private var id = ""
        private var port = 0

        init(_ instance: String, _ type: String, _ domain: String, _ interface: UInt32, _ owner: LocalDiscovery) {
            self.instance = instance
            self.owner = owner
            let status = DNSServiceResolve(&resolver, 0, interface, instance, type, domain, { _, _, interface, error, _, host, port, length, txt, context in
                guard LocalDiscovery.succeeded(error, "resolve"), let host, let context else { return }
                Unmanaged<Lookup>.fromOpaque(context).takeUnretainedValue()
                    .resolved(host, Int(UInt16(bigEndian: port)), UnsafeBufferPointer(start: txt, count: Int(length)), interface)
            }, Unmanaged.passUnretained(self).toOpaque())
            resolver = owner.attach(resolver, status, "resolve")
        }

        deinit {
            resolver.map(DNSServiceRefDeallocate)
            addresses.map(DNSServiceRefDeallocate)
        }

        private func resolved(_ host: UnsafePointer<CChar>, _ port: Int, _ txt: UnsafeBufferPointer<UInt8>, _ interface: UInt32) {
            guard let id = LocalDiscovery.id(instance: instance, txt: txt) else { return }
            self.id = id
            self.port = port
            addresses.map(DNSServiceRefDeallocate)
            addresses = nil
            let both = DNSServiceProtocol(kDNSServiceProtocol_IPv4 | kDNSServiceProtocol_IPv6)
            let status = DNSServiceGetAddrInfo(&addresses, 0, interface, both, host, { _, flags, _, error, _, address, _, context in
                guard error == kDNSServiceErr_NoError, flags & kDNSServiceFlagsAdd != 0, let address, let context,
                      let host = NetworkMonitor.numeric(address) else { return }
                let me = Unmanaged<Lookup>.fromOpaque(context).takeUnretainedValue()
                me.owner.found(me.id, host, me.port)
            }, Unmanaged.passUnretained(self).toOpaque())
            addresses = owner.attach(addresses, status, "address")
        }
    }
}
