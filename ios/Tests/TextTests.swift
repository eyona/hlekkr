import XCTest
@testable import App

final class TextTests: XCTestCase {
    func testPlurals() {
        XCTAssertEqual(tr("connected_devices", 1), "1 appareil connecté")
        XCTAssertEqual(tr("connected_devices", 3), "3 appareils connectés")
        XCTAssertEqual(tr("folder_files_short", 0, "0 ko"), "0 fichier, 0 ko")
        XCTAssertEqual(tr("held_files", 2, "25 Mo"), "2 fichiers de plus de 25 Mo attendent le Wi-Fi")
        XCTAssertEqual(tr("offered_by", "bureau"), "Proposé par bureau")
    }

    func testLabels() {
        XCTAssertEqual(labelOf("problem_", "mass-deletion"), "Suppression massive en attente de confirmation")
        XCTAssertEqual(labelOf("problem_", "made-up"), "made-up")
    }

    func testTimes() {
        let now = instant("2026-12-24T12:00:00Z")!
        XCTAssertEqual(ago("2026-12-24T12:55:00.123456789+01:00", now: now), "il y a 5 min")
        XCTAssertEqual(ago("2026-12-23T11:00:00Z", now: now), "hier")
        XCTAssertEqual(ago("2026-12-21T11:00:00Z", now: now), "il y a 3 jours")
        XCTAssertNil(ago(nil, now: now))
    }

    func testRunes() {
        XCTAssertEqual(runes("Hé, a!"), "ᚺᛖ᛫ᚨ")
    }

    func testCode() {
        let scheme = Runtime.brand.urlScheme
        XCTAssertEqual(Code(" \(scheme)://pair?id=PD4E-X3AB&token=t\n")?.who, "PD4E-X3")
        XCTAssertEqual(Code("\(scheme)://join?id=PD4E-X3AB")?.kind, .join)
        XCTAssertNil(Code("https://pair?id=PD4E-X3AB"))
        XCTAssertNil(Code("\(scheme)://pair"))
    }

    func testPlaces() {
        XCTAssertEqual(Place(label: "a/b", taken: []).name, "a_b")
        XCTAssertEqual(Place(label: "../x", taken: []).name, "_x")
        XCTAssertEqual(Place(label: " . ", taken: []).name, tr("folder_default"))
        XCTAssertEqual(Place(label: "Été", taken: [Place(name: "été"), Place(name: "Été 2")]).name, "Été 3")
        XCTAssertEqual(Place(path: "/var/mobile/X/Documents/Notes/2026")?.name, "Notes/2026")
        XCTAssertNil(Place(path: "/var/mobile/X/Library"))
        XCTAssertNotNil(newID("Été à la mer").wholeMatch(of: /ete-a-la-mer-[a-z0-9]{5}/))
        XCTAssertNotNil(newID("???").wholeMatch(of: /dossier-[a-z0-9]{5}/))
    }

    func testRecord() {
        let txt = LocalDiscovery.txt(["id=ABCD", "v=1"])
        txt.withUnsafeBufferPointer { b in
            XCTAssertEqual(LocalDiscovery.id(instance: "abcd", txt: b), "ABCD")
            XCTAssertNil(LocalDiscovery.id(instance: "efgh", txt: b))
        }
    }
}
