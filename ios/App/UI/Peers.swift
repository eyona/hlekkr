import SwiftUI

extension Peer {
    /// Connected now, seen by this phone, or seen through another device of
    /// the group when that is more recent (D64).
    var seen: String {
        if connected { return tr("connected_now") }
        if let via = seenVia, let who = via.name.nonEmpty, let when = ago(via.at) { return tr("seen_via", who, when) }
        return ago(lastSeen).map { tr("last_seen", $0) } ?? tr("never_seen")
    }

    var kind: String {
        tr(untrusted ? "trust_untrusted_short" : "trust_trusted_short") + (hub ? " · " + tr("hub") : "")
    }
}

/// A device of the group: its name, trust, and when it was last connected.
struct PeerRow: View {
    var peer: Peer

    var body: some View {
        let problem = peer.problem.nonEmpty
        Item(peer.title, [peer.kind, peer.seen, problem].compactMap { $0 }.joined(separator: "\n"),
             color: problem == nil ? .quiet : .bad) {
            Badge(peer.untrusted ? "lock" : "desktopcomputer", peer.connected ? .good : .quiet)
        }
    }
}

struct PeersScreen: View {
    @Environment(Device.self) private var device

    var body: some View {
        Page(title: tr("tab_devices")) {
            Section {
                if device.peers?.isEmpty == true { Text(tr("group_empty")).foregroundStyle(Color.quiet) }
                ForEach(device.peers ?? []) { p in NavigationLink(value: Route.peer(p.id)) { PeerRow(peer: p) } }
            } header: {
                Title(tr("group_title"))
            }
            NavigationLink(value: Route.addDevice) { Item(tr("add_device")) { Badge("plus", .quiet) } }
        }
    }
}

/// One device of the group (D43): its identifier and addresses, the folders
/// this phone shares with it, and its removal from the group.
struct PeerScreen: View {
    @Environment(Device.self) private var device
    @Environment(Navigation.self) private var nav
    var id: String

    @State private var removing = false

    var body: some View {
        let peer = device.peer(id)
        let who = peer?.title ?? String(id.prefix(7))
        Page(title: who) {
            if let peer {
                content(peer, who)
            } else {
                Text(tr("device_gone")).foregroundStyle(Color.quiet)
            }
        }
        .confirmationDialog(tr("device_remove_title", who), isPresented: $removing, titleVisibility: .visible) {
            Button(tr("device_remove_confirm"), role: .destructive) {
                Task {
                    await device.act("DELETE", "/devices/\(id)", done: tr("device_removed", who))
                    if device.peer(id) == nil { nav.back() }
                }
            }
        } message: {
            Text(tr("device_remove_text"))
        }
    }

    @ViewBuilder private func content(_ peer: Peer, _ who: String) -> some View {
        let folders = device.folders ?? []
        let shared = folders.filter { ($0.devices ?? []).contains(id) }
        let others = folders.filter { !($0.devices ?? []).contains(id) && $0.type != "vault" }
        Section {
            PeerRow(peer: peer)
            CopyID(title: tr("device_id_title"), detail: id, id: id)
        }
        if let addresses = peer.addresses, !addresses.isEmpty {
            Section { ForEach(addresses, id: \.self) { Text($0) } } header: { Title(tr("device_addresses")) }
        }
        Section {
            if shared.isEmpty { Text(tr("device_folders_none")).foregroundStyle(Color.quiet) }
            ForEach(shared) { f in
                NavigationLink(value: Route.folder(f.id)) { Item(f.title, f.stateText) { Badge("folder", f.tone.color) } }
            }
            if !others.isEmpty {
                Menu(tr("share_folder")) {
                    ForEach(others) { f in
                        Button(f.title) {
                            Task {
                                await device.act("POST", "/folders/\(f.id)/devices", ["device": id], done: tr("shared_done", f.title, who))
                            }
                        }
                    }
                }
                .foregroundStyle(Color.accent)
            }
        } header: {
            Title(tr("device_folders"))
        }
        Section {
            Act(tr("device_remove"), role: .destructive) { removing = true }
        } footer: {
            Text(tr("device_remove_note")).foregroundStyle(Color.quiet)
        }
    }
}

/// A row that gives a device ID, and copies it.
struct CopyID: View {
    @Environment(Device.self) private var device
    var title: String
    var detail: String
    var id: String

    var body: some View {
        HStack {
            Item(title, detail)
            Button(tr("copy_id"), systemImage: "doc.on.doc") {
                UIPasteboard.general.string = id
                device.message = tr("copied")
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
        }
    }
}
