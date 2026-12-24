import SwiftUI

/// The screens above the home screen.
enum Route: Hashable {
    case folder(String)
    case accept(String)
    case newFolder
    case peers
    case peer(String)
    case addDevice
    case scan
    /// A code to use: asked first when it came from elsewhere.
    case join(String, ask: Bool)
    case showCode
    case settings
    case licenses
}

@MainActor @Observable
final class Navigation {
    var path: [Route] = []

    func open(_ r: Route) { path.append(r) }

    /// Puts a screen in place of the current one: a step that is over.
    func replace(_ r: Route) {
        guard !path.isEmpty else { return open(r) }
        path[path.count - 1] = r
    }

    func back() { _ = path.popLast() }

    func home() { path = [] }
}

struct Root: View {
    @Environment(Device.self) private var device
    @State var nav = Navigation()

    var body: some View {
        Group {
            switch device.phase {
            case .naming: Welcome()
            case .starting: Splash(error: nil)
            case .failed(let why): Splash(error: why)
            case .running: screens
            }
        }
        .environment(nav)
        .overlay(alignment: .bottom) { toast }
        .onOpenURL { nav.open(.join($0.absoluteString, ask: true)) }
    }

    private var screens: some View {
        @Bindable var nav = nav
        return NavigationStack(path: $nav.path) {
            Home().navigationDestination(for: Route.self) { route in
                switch route {
                case .folder(let id): FolderScreen(id: id)
                case .accept(let id): FolderForm(offered: id)
                case .newFolder: FolderForm(offered: nil)
                case .peers: PeersScreen()
                case .peer(let id): PeerScreen(id: id)
                case .addDevice: AddDeviceScreen()
                case .scan: ScanScreen()
                case .join(let code, let ask): JoinScreen(code: code, ask: ask).id(code)
                case .showCode: ShowCodeScreen()
                case .settings: SettingsScreen()
                case .licenses: LicensesScreen()
                }
            }
        }
    }

    @ViewBuilder private var toast: some View {
        if let text = device.message {
            Text(text)
                .font(.subheadline)
                .foregroundStyle(Color.page)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(Color.ink, in: .rect(cornerRadius: 12))
                .padding()
                .onTapGesture { device.message = nil }
                .task(id: text) {
                    UIAccessibility.post(notification: .announcement, argument: text)
                    try? await Task.sleep(for: .seconds(4))
                    if !Task.isCancelled { device.message = nil }
                }
        }
    }
}

/// While the core starts, or if it cannot.
private struct Splash: View {
    var error: String?

    var body: some View {
        VStack(spacing: 16) {
            RuneStone(tone: error == nil ? .busy : .bad, ring: Runtime.brand.displayName)
            Text(error ?? tr("loading")).foregroundStyle(error == nil ? Color.quiet : Color.bad)
        }
        .multilineTextAlignment(.center)
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.page)
    }
}

/// First use: what this is, and the name the other devices will show.
private struct Welcome: View {
    @Environment(Device.self) private var device
    @State private var name = UIDevice.current.name
    @State private var busy = false

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                RuneStone(tone: .good, ring: Runtime.brand.displayName).padding(.top, 48)
                Text(tr("intro_what_title")).font(.title.weight(.heavy))
                Text(tr("intro_what_text", Runtime.brand.displayName)).foregroundStyle(Color.quiet)
                VStack(alignment: .leading, spacing: 8) {
                    Text(tr("welcome_name")).font(.subheadline).foregroundStyle(Color.accent)
                    TextField(tr("welcome_name"), text: $name)
                        .submitLabel(.done)
                        .padding(14)
                        .background(Color.card, in: .rect(cornerRadius: 12))
                        .overlay { RoundedRectangle(cornerRadius: 12).stroke(Color.line) }
                    Text(tr("welcome_name_text")).font(.footnote).foregroundStyle(Color.quiet)
                }
                .multilineTextAlignment(.leading)
                Button(tr("next")) {
                    busy = true
                    Task { await device.create(name: name.trimmingCharacters(in: .whitespacesAndNewlines)) }
                }
                .buttonStyle(Primary())
                .disabled(busy || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .multilineTextAlignment(.center)
            .padding(24)
        }
        .foregroundStyle(Color.ink)
        .background(Color.page)
    }
}
