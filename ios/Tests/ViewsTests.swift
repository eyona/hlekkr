import SwiftUI
import XCTest
@testable import App

/// Draws each screen, on a phone that has a device, a folder and an offer.
/// With GRAB_DIR set (TEST_RUNNER_GRAB_DIR for xcodebuild), a picture of each
/// is saved there, light and dark.
final class ViewsTests: DeviceCase {
    func testEachScreen() async throws {
        try await draw("bienvenue", [])
        let there = try await pair()
        try await draw("dossier-propose", [.accept("notes-x")])
        await device.act("POST", "/folders", ["id": "notes-x", "path": "~/Documents/Notes test"])
        try await wait("folder") { device.folders?.first?.localFiles == 1 }
        try FileManager.default.createDirectory(at: there.deletingLastPathComponent().appending(path: "Photos"), withIntermediateDirectories: true)
        _ = try ask("POST", "/folders", ["id": "photos-x", "label": "Photos", "devices": [device.status!.deviceId],
                                         "path": there.deletingLastPathComponent().appending(path: "Photos").path])
        try await wait("second offer") { device.status?.offered?.isEmpty == false }
        let peer = try XCTUnwrap(device.peers?.first?.id)
        let screens: [(String, Route?)] = [
            ("accueil", nil), ("dossier", .folder("notes-x")), ("nouveau-dossier", .newFolder), ("appareils", .peers),
            ("appareil", .peer(peer)), ("ajouter", .addDevice), ("scanner", .scan), ("code", .showCode),
            ("rejoindre", .join("\(Runtime.brand.urlScheme)://pair?id=\(peer)&token=t", ask: true)),
            ("adopter", .join("\(Runtime.brand.urlScheme)://join?id=\(peer)&token=t", ask: true)),
            ("reglages", .settings), ("licences", .licenses),
        ]
        for (name, route) in screens { try await draw(name, route.map { [$0] } ?? []) }
        let code = try JSONDecoder().decode(PairingCode.self, from: await device.send("POST", "/pairing", ["kind": "pair"]))
        XCTAssertNotNil(code.qr)
        try await draw("code-montre") {
            Page(title: tr("add_show")) { Bare { ShownCode(code: code) {} } }.environment(device)
        }
    }

    private func draw(_ name: String, _ path: [Route]) async throws {
        try await draw(name) {
            let nav = Navigation()
            nav.path = path
            return Root(nav: nav).environment(device).tint(.accent)
        }
    }

    private func draw(_ name: String, _ view: () -> some View) async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        for style in [UIUserInterfaceStyle.dark, .light] {
            let window = UIWindow(windowScene: scene)
            window.overrideUserInterfaceStyle = style
            window.rootViewController = UIHostingController(rootView: view())
            window.makeKeyAndVisible()
            try await Task.sleep(for: .milliseconds(500))
            let picture = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
                XCTAssertTrue(window.drawHierarchy(in: window.bounds, afterScreenUpdates: true), name)
            }
            if let into = ProcessInfo.processInfo.environment["GRAB_DIR"] {
                let file = URL(filePath: into).appending(path: name + (style == .dark ? "" : "-clair") + ".png")
                try XCTUnwrap(picture.pngData()).write(to: file)
            }
            window.isHidden = true
        }
    }
}
