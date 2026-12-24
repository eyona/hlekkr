import SwiftUI

@main
struct Main: App {
    @State private var device = Device()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            Root()
                .environment(device)
                .tint(.accent)
        }
        .onChange(of: phase, initial: true) { _, now in
            switch now {
            case .active: Task { await device.enterForeground() }
            case .background: Task { await device.enterBackground() }
            default: break
            }
        }
    }
}
