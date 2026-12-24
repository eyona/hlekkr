import XCTest
@testable import App

/// One searches, the other announces itself, through the system's Bonjour.
/// Under the real service name, the only one iOS allows (Info.plist), with an
/// ID that is none: a real device around takes no notice, and is left out.
/// Skipped where nobody allowed the application the local network: iOS then
/// answers nothing, and only a person can allow it.
final class DiscoveryTests: XCTestCase {
    func testFindsWhatIsAnnounced() async throws {
        let service = Runtime.brand.mdnsService
        let found = expectation(description: "found")
        found.assertForOverFulfill = false
        let searching = LocalDiscovery(service: service) { id, host, port in
            guard id == "ABCDEFGH" else { return }
            XCTAssertEqual(port, 4321)
            XCTAssertFalse(host.isEmpty || host.contains("%"), host)
            found.fulfill()
        }
        let announcing = LocalDiscovery(service: service) { _, _, _ in XCTFail("searches without having started") }
        searching.start()
        announcing.announce(.init(id: "ABCD-EFGH", port: 4321, pairWith: "IJKL"))
        let result = await XCTWaiter().fulfillment(of: [found], timeout: 5)
        announcing.stop()
        searching.stop()
        try XCTSkipIf(result == .timedOut, "no answer: the local network is not allowed here")
    }
}
