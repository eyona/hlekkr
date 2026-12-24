import Core
import Foundation

/// The running core, one per process, and the order of what is asked of it:
/// requests run side by side, off the main thread; starting and stopping
/// wait for those under way and hold back the next ones. Everything goes
/// through the local API's JSON contract (docs/API.md).
final class Runtime: @unchecked Sendable {
    enum Failure: LocalizedError {
        case stopped

        var errorDescription: String? { "the core is not running" }
    }

    /// Names from core/brand: the project's name is written nowhere else.
    struct Brand: Decodable {
        var displayName: String
        var urlScheme: String
        var mdnsService: String
        var cli: String
    }

    static let brand = try! JSONDecoder().decode(Brand.self, from: Data(MobileBrand().utf8))

    private let queue = DispatchQueue(label: "core", attributes: .concurrent)
    private var core: MobileCore? // changed under a barrier, read on the queue
    private let lock = NSLock()
    private var wanted = false // under lock

    private let directory: URL
    private let secrets: MobileSecretStoreProtocol
    private let listener: Listener

    /// `directory` holds the configuration and the state.
    init(directory: URL, secrets: MobileSecretStoreProtocol, onEvent: @escaping (Event) -> Void) {
        self.directory = directory
        self.secrets = secrets
        listener = Listener(onEvent)
    }

    private var configuration: URL { directory.appending(path: "config") }

    /// Whether this device exists already: `start` creates it otherwise.
    var isNew: Bool {
        !FileManager.default.fileExists(atPath: configuration.appending(path: "config.toml").path)
    }

    /// Starts the core, or leaves it running. `name` is the device's, on
    /// first use.
    func start(name: String) async throws {
        want(true)
        try await run(flags: .barrier) { [self] in
            guard core == nil else { return }
            // The index and the keys go together: a backup that would carry
            // one without the other to another phone carries neither.
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            var url = directory
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try url.setResourceValues(values)
            var error: NSError?
            core = MobileStart(configuration.path, directory.appending(path: "state").path, name, secrets, listener, &error)
            if let error { throw error }
        }
    }

    /// Says that the core is not wanted any more: `stop` then stops it,
    /// unless `start` came in between.
    func release() { want(false) }

    func stop() async {
        try? await run(flags: .barrier) { [self] in
            guard !isWanted else { return }
            core?.stop()
            core = nil
        }
    }

    func call(_ method: String, _ path: String, _ body: [String: Any]? = nil) async throws -> Data {
        let json = try body.map { String(decoding: try JSONSerialization.data(withJSONObject: $0), as: UTF8.self) }
        return try await running { core in
            var error: NSError?
            let answer = core.call(method, path: path, body: json ?? "", error: &error)
            if let error { throw error }
            return Data(answer.utf8)
        }
    }

    func setNetwork(_ kind: String, addresses: [String]) async {
        let json = String(decoding: (try? JSONEncoder().encode(addresses)) ?? Data("[]".utf8), as: UTF8.self)
        try? await running { try $0.setNetwork(kind, addressesJSON: json) }
    }

    func deviceFound(_ id: String, host: String, port: Int) async {
        try? await running { try $0.deviceFound(id, host: host, port: port) }
    }

    /// Exchanges what there is to exchange, for `seconds` at most.
    func syncOnce(seconds: Int) async {
        try? await running { _ = $0.syncOnce(seconds) }
    }

    private func running<T>(_ body: @escaping (MobileCore) throws -> T) async throws -> T {
        try await run(flags: []) { [self] in
            guard let core else { throw Failure.stopped }
            return try body(core)
        }
    }

    private func run<T>(flags: DispatchWorkItemFlags, _ body: @escaping () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { c in
            queue.async(flags: flags) { c.resume(with: Result(catching: body)) }
        }
    }

    private var isWanted: Bool { lock.withLock { wanted } }

    private func want(_ value: Bool) { lock.withLock { wanted = value } }

    private final class Listener: NSObject, MobileEventListenerProtocol {
        private let onEvent: (Event) -> Void

        init(_ onEvent: @escaping (Event) -> Void) { self.onEvent = onEvent }

        func onEvent(_ json: String?) {
            guard let json, let e = try? JSONDecoder().decode(Event.self, from: Data(json.utf8)) else { return }
            onEvent(e)
        }
    }
}
