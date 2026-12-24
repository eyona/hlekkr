import Core
import XCTest
@testable import App

/// The application's own device against a second core in the same process,
/// on a free port of this machine: no other device is involved.
@MainActor
class DeviceCase: XCTestCase {
    var directory: URL!
    let secrets = KeychainStore(service: "tests")
    var device: Device!
    var desktop: MobileCore!

    private final class Memory: NSObject, MobileSecretStoreProtocol {
        private var values: [String: Data] = [:]
        private let lock = NSLock()

        func load(_ name: String?) throws -> Data { lock.withLock { values[name!] ?? Data() } }
        func save(_ name: String?, data: Data?) throws { lock.withLock { values[name!] = data } }
    }

    override func setUp() async throws {
        directory = .temporaryDirectory.appending(path: UUID().uuidString)
        try write(name: "bureau", in: directory.appending(path: "desktop/config"))
        var error: NSError?
        desktop = MobileStart(directory.appending(path: "desktop/config").path, directory.appending(path: "desktop/state").path,
                              "bureau", Memory(), nil, &error)
        XCTAssertNil(error)
        device = Device(directory: directory.appending(path: "phone"), secrets: secrets)
    }

    override func tearDown() async throws {
        await device.enterBackground()
        desktop.stop()
        try secrets.clear()
        for f in device.folders ?? [] {
            if let p = Place(path: f.path) { try? FileManager.default.removeItem(at: .documentsDirectory.appending(path: p.name)) }
        }
        try FileManager.default.removeItem(at: directory)
    }

    func write(name: String, in config: URL) throws {
        try FileManager.default.createDirectory(at: config, withIntermediateDirectories: true)
        try "[device]\nname = \"\(name)\"\nlisten = [\"127.0.0.1:0\"]\nlocal_discovery = false\n"
            .write(to: config.appending(path: "config.toml"), atomically: true, encoding: .utf8)
    }

    func ask(_ method: String, _ path: String, _ body: [String: Any] = [:]) throws -> Data {
        var error: NSError?
        let json = String(decoding: try JSONSerialization.data(withJSONObject: body), as: UTF8.self)
        let answer = desktop.call(method, path: path, body: json, error: &error)
        if let error { throw error }
        return Data(answer.utf8)
    }

    func wait(_ what: String, _ condition: () async throws -> Bool) async throws {
        for _ in 0..<200 {
            if try await condition() { return }
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTFail("timeout: \(what)")
    }

    /// Creates the phone, then a folder on the desktop with a file in it,
    /// and joins the desktop with its code, which offers the folder.
    func pair() async throws -> URL {
        // Port 0: the real one may be taken on the machine that runs this.
        try write(name: "téléphone", in: directory.appending(path: "phone/config"))
        await device.create(name: "téléphone")
        try await wait("status") { device.status != nil }
        let there = directory.appending(path: "Notes")
        try FileManager.default.createDirectory(at: there, withIntermediateDirectories: true)
        try "bonjour".write(to: there.appending(path: "Été.txt"), atomically: true, encoding: .utf8)
        _ = try ask("POST", "/folders", ["id": "notes-x", "label": "Notes test", "path": there.path])
        let code = try JSONDecoder().decode(PairingCode.self, from: ask("POST", "/pairing", ["kind": "pair", "folders": ["notes-x"]]))
        let c = try XCTUnwrap(Code(code.payload))
        let result = try await device.pair(["payload": c.text], with: c.id)
        XCTAssertEqual(result.name, "bureau")
        XCTAssertEqual(result.selfTrust, "trusted")

        try await wait("offer") { device.status?.offered?.first?.id == "notes-x" }
        return there
    }
}

final class DeviceTests: DeviceCase {
    func testKeychain() throws {
        XCTAssertEqual(try secrets.load("a"), Data())
        try secrets.save("a", data: Data([1]))
        try secrets.save("a", data: Data([2, 3]))
        XCTAssertEqual(try secrets.load("a"), Data([2, 3]))
        try secrets.save("a", data: Data())
        XCTAssertEqual(try secrets.load("a"), Data())
        try secrets.save("b", data: Data([4]))
        try secrets.clear()
        XCTAssertEqual(try secrets.load("b"), Data())
    }

    func testFirstUseForgetsAnEarlierInstallation() async throws {
        try secrets.save("identity.key", data: Data("left behind".utf8))
        XCTAssertEqual(device.phase, .naming)
        // Port 0: the real one may be taken on the machine that runs this.
        try write(name: "téléphone", in: directory.appending(path: "phone/config"))
        await device.create(name: "téléphone")
        XCTAssertEqual(device.phase, .running)
    }

    /// Pairs, accepts a folder, exchanges both ways, and does it again after
    /// having left the screen: the core stopped, and started again.
    func testPairAcceptAndSync() async throws {
        let there = try await pair()
        let identity = device.status!.deviceId

        let place = Place(label: "Notes test", taken: [])
        await device.act("POST", "/folders", ["id": "notes-x", "path": place.corePath])
        XCTAssertNil(device.message)
        let here = URL.documentsDirectory.appending(path: place.name)
        try await wait("file received") { (try? String(contentsOf: here.appending(path: "Été.txt"), encoding: .utf8)) == "bonjour" }
        let path = try XCTUnwrap(device.folders?.first?.path)
        XCTAssertEqual(Place(path: path), place)
        // Kept from "~": the application's data can move.
        let config = try String(contentsOf: directory.appending(path: "phone/config/config.toml"), encoding: .utf8)
        XCTAssertTrue(config.contains("~/Documents/Notes test"), config)

        await device.enterBackground()
        do {
            _ = try await device.get("/status") as Status
            XCTFail("still running")
        } catch {}
        try "du téléphone".write(to: here.appending(path: "retour.txt"), atomically: true, encoding: .utf8)
        await device.enterForeground()
        XCTAssertEqual(device.phase, .running)
        try await wait("status") { device.status?.connected == 1 }
        XCTAssertEqual(device.status?.deviceId, identity)
        try await wait("file sent") { FileManager.default.fileExists(atPath: there.appending(path: "retour.txt").path) }
    }

    /// Coming back at once: what was stopping goes on.
    func testLeaveAndComeBack() async throws {
        try write(name: "téléphone", in: directory.appending(path: "phone/config"))
        await device.create(name: "téléphone")
        let left = Task { await device.enterBackground() }
        await Task.yield()
        await device.enterForeground()
        await left.value
        let s: Status = try await device.get("/status")
        XCTAssertEqual(s.name, "téléphone")
    }
}
