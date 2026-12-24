import SwiftUI

/// The only top-level screen (D47). It answers "is everything safe?" first,
/// then shows the problems, the folders with those offered, and the devices.
/// Adding goes through "+", settings through the gear; pulling down
/// synchronizes now.
struct Home: View {
    @Environment(Device.self) private var device
    @Environment(Navigation.self) private var nav

    var body: some View {
        Page(title: Runtime.brand.displayName) {
            if let status = device.status {
                Section { Hero(status: status, peers: device.peers ?? []) }
                    .listRowInsets(EdgeInsets())
                ForEach(Array((status.problems ?? []).enumerated()), id: \.offset) { ProblemCard(problem: $1) }
                if let folders = device.folders { self.folders(folders, status) }
                if let peers = device.peers { self.peers(peers) }
            }
        }
        .refreshable {
            // The exchange goes on: the stone shows it.
            Task { await device.synchronize() }
            device.message = tr("sync_requested")
            try? await Task.sleep(for: .milliseconds(800))
        }
        .toolbar {
            Menu {
                Button { nav.open(.addDevice) } label: { Label(tr("add_device"), systemImage: "desktopcomputer") }
                Button { nav.open(.newFolder) } label: { Label(tr("folder_new"), systemImage: "folder") }
            } label: {
                Label(tr("add_menu"), systemImage: "plus")
            }
            Button { nav.open(.settings) } label: { Label(tr("tab_settings"), systemImage: "gearshape") }
        }
    }

    private func folders(_ folders: [Folder], _ status: Status) -> some View {
        Section {
            if folders.isEmpty, status.offered?.isEmpty != false {
                Text(tr("folders_empty")).foregroundStyle(Color.quiet)
            }
            ForEach(folders) { f in
                NavigationLink(value: Route.folder(f.id)) {
                    let warn = f.tone == .bad || f.tone == .attention
                    Item(f.title, f.summary, color: warn ? f.tone.color : .quiet) { FolderBadge(folder: f) }
                }
            }
            ForEach(status.offered ?? []) { o in
                HStack {
                    Item(o.title, tr("offered_by", name(o.device))) { Badge("folder", .quiet) }
                    Button(tr("accept")) { nav.open(.accept(o.id)) }.buttonStyle(.bordered)
                }
            }
            ForEach(status.ignored ?? []) { o in
                NavigationLink(value: Route.accept(o.id)) {
                    Item(o.title, tr("ignored_by", name(o.device))) { Badge("folder", .quiet) }
                }
            }
        } header: {
            Title(tr("tab_folders"))
        }
    }

    /// Up to three devices, connected first; all of them in "Tout voir".
    private func peers(_ peers: [Peer]) -> some View {
        Section {
            if peers.isEmpty {
                NavigationLink(value: Route.addDevice) { Item(tr("add_device")) { Badge("plus", .quiet) } }
            }
            ForEach((peers.filter(\.connected) + peers.filter { !$0.connected }).prefix(3)) { p in
                NavigationLink(value: Route.peer(p.id)) { PeerRow(peer: p) }
            }
            if peers.count > 3 { NavigationLink(tr("see_all"), value: Route.peers) }
        } header: {
            Title(tr("tab_devices"))
        }
    }

    private func name(_ id: String) -> String { device.peer(id)?.title ?? String(id.prefix(7)) }
}

/// The state in one sentence, on the site's stone, with what follows from it.
private struct Hero: View {
    @Environment(Navigation.self) private var nav
    var status: Status
    var peers: [Peer]

    private var state: (tone: Tone, title: String) {
        if status.devices == 0 { return (.idle, tr("hero_alone")) }
        switch status.state {
        case "error": return (.bad, tr("hero_error"))
        case "warning": return (.attention, tr("hero_warning"))
        case "syncing": return (.busy, tr("hero_syncing"))
        default: return (.good, tr("hero_ok"))
        }
    }

    private var line: String {
        if status.devices == 0 { return tr("hero_alone_text") }
        if status.network == "none" { return tr("hero_offline") }
        if status.connected > 0 {
            let network = status.network.nonEmpty.map { " · " + labelOf("network_", $0) } ?? ""
            return tr("connected_devices", status.connected) + network
        }
        let latest = peers.compactMap { p in instant(p.lastSeen).map { ($0, p.lastSeen) } }.max { $0.0 < $1.0 }
        return ago(latest?.1).map { tr("hero_last_contact", $0) } ?? tr("hero_no_contact")
    }

    var body: some View {
        VStack(spacing: 10) {
            // The ring spells the group: this application's name, then the devices'.
            RuneStone(tone: state.tone, ring: ([Runtime.brand.displayName] + peers.map(\.title)).joined(separator: " "))
            Text(state.title).font(.title2.weight(.heavy)).foregroundStyle(Color.ink)
            Text(line).font(.subheadline).foregroundStyle(Color.quiet)
            if status.devices == 0 {
                Button { nav.open(.addDevice) } label: { Label(tr("add_device"), systemImage: "plus") }
                    .buttonStyle(Primary())
                    .padding(.top, 6)
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(20)
    }
}

/// The site's rune stone: two rings and names in runes between them, turning
/// while files move, around the state's icon in a glow of its color.
struct RuneStone: View {
    @Environment(\.accessibilityReduceMotion) private var still
    var tone: Tone
    var ring: String

    private var letters: [Character] {
        let base = runes(ring) + "᛫"
        guard base.count > 1 else { return [] }
        // About forty runes around, the names repeated to fill the ring.
        return Array(String(repeating: base, count: max(1, (40 + base.count / 2) / base.count)))
    }

    var body: some View {
        let moving = tone == .busy && !still
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !moving)) { time in
            Canvas { context, size in
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                let outer = size.width / 2 - 1
                let inner = outer - 24
                func circle(_ r: CGFloat) -> Path {
                    Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: 2 * r, height: 2 * r))
                }
                context.stroke(circle(outer), with: .color(.ring))
                context.stroke(circle(inner), with: .color(.ring))
                let glow = Gradient(colors: [tone.color.opacity(0.25), tone.color.opacity(0)])
                context.fill(circle(inner * 0.85), with: .radialGradient(glow, center: center, startRadius: 0, endRadius: inner * 0.85))
                // One turn in 24 seconds.
                let turn = moving ? time.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 24) / 24 : 0
                for (i, c) in letters.enumerated() {
                    var one = context
                    one.translateBy(x: center.x, y: center.y)
                    one.rotate(by: .degrees(360 * (turn + Double(i) / Double(letters.count))))
                    one.draw(Text(String(c)).font(.system(size: 12)).foregroundStyle(Color.rune),
                             at: CGPoint(x: 0, y: -(outer + inner) / 2))
                }
            }
        }
        .frame(width: 156, height: 156)
        .overlay { Image(systemName: tone.symbol).font(.system(size: 42, weight: .semibold)).foregroundStyle(tone.color) }
        .accessibilityHidden(true)
    }
}

/// A problem: what, where, from which device, and the action it calls for.
private struct ProblemCard: View {
    @Environment(Device.self) private var device
    @Environment(Navigation.self) private var nav
    var problem: Problem

    private var tone: Tone { problem.level == "error" ? .bad : .attention }

    var body: some View {
        Section {
            HStack(alignment: .top, spacing: 14) {
                Badge(tone)
                VStack(alignment: .leading, spacing: 4) {
                    Text(labelOf("problem_", problem.kind)).font(.headline)
                    let place = [problem.folder, problem.name].compactMap(\.nonEmpty).joined(separator: " › ")
                    if !place.isEmpty { Text(place).font(.subheadline).foregroundStyle(tone.color) }
                    if let m = problem.message.nonEmpty { Text(m).font(.subheadline).foregroundStyle(Color.quiet) }
                    if let source = problem.source.nonEmpty {
                        // Another device's problem: its name, and when it listed it.
                        let who = problem.sourceName.nonEmpty ?? String(source.prefix(7))
                        Text(ago(problem.reported).map { tr("reported_by_at", who, $0) } ?? tr("reported_by", who))
                            .font(.footnote).foregroundStyle(Color.quiet)
                    }
                }
            }
            if problem.source.nonEmpty == nil, let folder = problem.folder.nonEmpty,
               ["rescan", "confirm-deletions", "resolve-conflict"].contains(problem.action) {
                Act(tr("open_folder")) { nav.open(.folder(folder)) }
            }
            if problem.action == "dismiss" {
                Act(tr("dismiss")) {
                    Task {
                        await device.act("POST", "/problems/dismiss", [
                            "kind": problem.kind, "folder": problem.folder ?? "",
                            "device": problem.device ?? "", "source": problem.source ?? "",
                        ])
                    }
                }
            }
        }
    }
}
