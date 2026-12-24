import Foundation
import Observation
import UIKit

/// This device as the screens see it: the core's life, which follows the
/// application's, and what it last answered.
///
/// iOS freezes an application a few seconds after it leaves the screen, and
/// takes its sockets back. So the core runs while the application is open;
/// when it closes, what is under way is finished in the time the system
/// gives, and the core stops, its index closed (D69).
@MainActor @Observable
final class Device {
    enum Phase: Equatable {
        /// First use: iOS tells an application no name to give the phone.
        case naming
        case starting
        case running
        case failed(String)
    }

    private(set) var phase = Phase.starting
    private(set) var status: Status?
    private(set) var folders: [Folder]?
    private(set) var peers: [Peer]?
    /// The latest pairing, for the screen that shows a code.
    private(set) var paired: Event?
    /// A short message at the bottom of the screen.
    var message: String?

    @ObservationIgnored private var runtime: Runtime!
    @ObservationIgnored private let secrets: KeychainStore
    @ObservationIgnored private var discovery: LocalDiscovery!
    @ObservationIgnored private var monitor: NetworkMonitor!
    @ObservationIgnored private var network: (kind: String, addresses: [String])?
    @ObservationIgnored private var active = false
    /// The system froze the application before the core had stopped: its
    /// sockets are gone, it has to start again.
    @ObservationIgnored private var frozen = false
    @ObservationIgnored private var polling: Task<Void, Never>?
    /// A known device is on this network: this one announces itself there,
    /// and on no other, where its ID would only make it recognizable.
    @ObservationIgnored private var peerNearby = false
    @ObservationIgnored private var pairingWith: String?

    init(directory: URL = .applicationSupportDirectory.appending(path: "core"),
         secrets: KeychainStore = KeychainStore(service: Bundle.main.bundleIdentifier ?? "core")) {
        self.secrets = secrets
        runtime = Runtime(directory: directory, secrets: secrets) { [weak self] e in
            Task { @MainActor in self?.received(e) }
        }
        discovery = LocalDiscovery(service: Runtime.brand.mdnsService) { [weak self] id, host, port in
            Task { @MainActor in await self?.found(id, host, port) }
        }
        monitor = NetworkMonitor { [weak self] kind, addresses in
            Task { @MainActor in await self?.changed(kind, addresses) }
        }
        monitor.start()
        if runtime.isNew { phase = .naming }
    }

    // MARK: Life

    /// First use: the phone's name, for the other devices.
    func create(name: String) async {
        do {
            try secrets.clear()
        } catch {
            phase = .failed(error.localizedDescription)
            return
        }
        await start(name: name)
    }

    /// The application is on the screen.
    func enterForeground() async {
        active = true
        if phase != .naming { await start(name: "") }
    }

    /// The application left the screen.
    func enterBackground() async {
        guard active else { return }
        active = false
        polling?.cancel()
        discovery.stop()
        runtime.release()
        var task = UIBackgroundTaskIdentifier.invalid
        let end = {
            guard task != .invalid else { return }
            UIApplication.shared.endBackgroundTask(task)
            task = .invalid
        }
        task = UIApplication.shared.beginBackgroundTask { [weak self] in
            self?.frozen = true
            end()
        }
        if phase == .running, peers?.isEmpty == false { await runtime.syncOnce(seconds: 20) }
        await runtime.stop()
        end()
    }

    private func start(name: String) async {
        active = true
        if frozen {
            frozen = false
            runtime.release()
            await runtime.stop()
        }
        if phase != .running { phase = .starting }
        do {
            try await runtime.start(name: name)
        } catch {
            phase = .failed(error.localizedDescription)
            return
        }
        phase = .running
        // Left again meanwhile: enterBackground is stopping it.
        guard active else { return }
        if let network { await runtime.setNetwork(network.kind, addresses: network.addresses) }
        polling?.cancel()
        polling = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    // MARK: Requests

    /// Reads the state again: the screens draw what changed.
    func refresh() async {
        async let s: Status? = poll("/status")
        async let f: [Folder]? = poll("/folders")
        async let p: [Peer]? = poll("/devices")
        let (status, folders, peers) = await (s, f, p)
        if let status, status != self.status { self.status = status }
        if let folders, folders != self.folders { self.folders = folders }
        if let peers, peers != self.peers { self.peers = peers }
        guard active else { return }
        // A long first exchange ends when the phone locks: it stays awake.
        UIApplication.shared.isIdleTimerDisabled = self.status?.state == "syncing"
        // Not before there is someone to look for: the first search has iOS
        // ask the person for the local network.
        if self.peers?.isEmpty == false { discovery.start() }
        announce()
    }

    func get<T: Decodable>(_ path: String) async throws -> T {
        try JSONDecoder().decode(T.self, from: try await runtime.call("GET", path))
    }

    /// A request made again and again: its failure is only logged.
    private func poll<T: Decodable>(_ path: String) async -> T? {
        do {
            return try await get(path)
        } catch Runtime.Failure.stopped {
            return nil
        } catch {
            NSLog("poll %@: %@", path, "\(error)")
            return nil
        }
    }

    @discardableResult
    func send(_ method: String, _ path: String, _ body: [String: Any]? = nil) async throws -> Data {
        let answer = try await runtime.call(method, path, body)
        await refresh()
        return answer
    }

    /// Sends a request whose failure is said at the bottom of the screen.
    func act(_ method: String, _ path: String, _ body: [String: Any]? = nil, done: String? = nil) async {
        do {
            try await send(method, path, body)
            if let done { message = done }
        } catch {
            message = friendly(error)
        }
    }

    /// Uses the code of another device.
    func pair(_ body: [String: Any], with id: String) async throws -> PairResult {
        pairingWith = id
        discovery.start()
        announce()
        defer {
            pairingWith = nil
            announce()
        }
        return try JSONDecoder().decode(PairResult.self, from: try await send("POST", "/pairing/use", body))
    }

    /// Exchanges what there is to exchange now.
    func synchronize() async {
        await runtime.syncOnce(seconds: 60)
        await refresh()
    }

    func peer(_ id: String) -> Peer? { peers?.first { $0.id == id } }

    // MARK: What happens around

    private func received(_ e: Event) {
        if e.type == "device-paired" { paired = e }
    }

    private func changed(_ kind: String, _ addresses: [String]) async {
        if let network, network.kind == kind, network.addresses == addresses { return }
        network = (kind, addresses)
        peerNearby = false
        announce()
        await runtime.setNetwork(kind, addresses: addresses)
    }

    private func found(_ id: String, _ host: String, _ port: Int) async {
        let label = LocalDiscovery.label(id)
        guard active, let status, label != LocalDiscovery.label(status.deviceId) else { return }
        await runtime.deviceFound(id, host: host, port: port)
        if !peerNearby, peers?.contains(where: { LocalDiscovery.label($0.id) == label }) == true {
            peerNearby = true
            announce()
        }
    }

    /// Announces this device while it uses a code, or near a known device:
    /// a computer behind a firewall then calls it (docs/PROTOCOL.md).
    private func announce() {
        guard active, peerNearby || pairingWith != nil, network?.kind != "none", let status, let port = Self.port(status) else {
            discovery.announce(nil)
            return
        }
        discovery.announce(.init(id: status.deviceId, port: port, pairWith: pairingWith))
    }

    /// The port the core listens on ("[::]:22100").
    static func port(_ status: Status) -> Int? {
        status.listen?.lazy.compactMap { $0.split(separator: ":").last.flatMap { Int($0) } }.first
    }
}
