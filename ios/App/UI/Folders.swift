import SwiftUI

extension Folder {
    /// What the folder's state means to the person.
    var tone: Tone {
        if state == "error" || !(errors ?? []).isEmpty || !(conflicts ?? []).isEmpty { return .bad }
        if paused { return .idle }
        if waitingNetwork == true || pendingDeletions > 0 { return .attention }
        if state == "scanning" || state == "syncing" || needFiles + needDeletions > 0 { return .busy }
        return .good
    }

    /// Its state in a few words: the most pressing thing first.
    var stateText: String {
        let wrong = [("files_in_error", errors?.count ?? 0), ("conflicts", conflicts?.count ?? 0)]
            .filter { $0.1 > 0 }.map { tr($0.0, $0.1) }
        if !wrong.isEmpty { return wrong.joined(separator: ", ") }
        if paused { return tr("folder_paused") }
        if waitingNetwork == true { return tr("waiting_wifi") }
        if needFiles + needDeletions > 0 { return tr("to_receive", needFiles + needDeletions) }
        return labelOf("folder_state_", state)
    }

    var summary: String {
        [stateText, type == "sendreceive" ? nil : labelOf("type_", type), tr("folder_files_short", localFiles, size(localBytes))]
            .compactMap { $0 }.joined(separator: " · ")
    }
}

struct FolderBadge: View {
    var folder: Folder

    var body: some View {
        folder.type == "vault" ? Badge("lock", .runic) : Badge("folder", .good)
    }
}

struct FolderScreen: View {
    @Environment(Device.self) private var device
    @Environment(Navigation.self) private var nav
    @Environment(\.openURL) private var openURL
    var id: String

    @State private var backup: Backup?
    @State private var files: FilePage?
    @State private var conflicts: [Conflict] = []
    @State private var limit = 100
    @State private var removing = false
    @State private var unsharing: String?

    private var folder: Folder? { device.folders?.first { $0.id == id } }

    var body: some View {
        Page(title: folder?.title ?? id) {
            if let f = folder {
                state(f)
                sharing(f)
                deletions(f)
                ForEach(conflicts, id: \.name) { ConflictCard(folder: id, conflict: $0, resolved: read) }
                errors(f)
                if let backup { BackupSection(backup: backup) }
                if f.type != "vault" {
                    NetworkSection(policy: Binding {
                        NetworkPolicy(wifiOnly: f.wifiOnly, maxSize: f.mobileMaxFileSize ?? 0)
                    } set: { policy in
                        Task { await device.act("POST", "/folders/\(id)/network", policy.body) }
                    })
                }
                fileList
                Section {
                    Act(tr("folder_remove"), role: .destructive) { removing = true }
                } footer: {
                    Text(tr("folder_remove_text")).foregroundStyle(Color.quiet)
                }
            }
        }
        .toolbar { if let f = folder { actions(f) } }
        .task(id: limit) {
            while !Task.isCancelled {
                await read()
                try? await Task.sleep(for: .seconds(5))
            }
        }
        .confirmationDialog(tr("folder_remove_title"), isPresented: $removing, titleVisibility: .visible) {
            Button(tr("folder_remove_confirm"), role: .destructive) {
                Task {
                    await device.act("DELETE", "/folders/\(id)")
                    if folder == nil { nav.back() }
                }
            }
        } message: {
            Text(tr("folder_remove_text"))
        }
        .modifier(Unsharing(folder: id, title: folder?.title ?? id, peer: $unsharing))
    }

    private func read() async {
        backup = try? await device.get("/folders/\(id)/backup")
        files = try? await device.get("/folders/\(id)/files?limit=\(limit)")
        conflicts = (try? await device.get("/folders/\(id)/conflicts")) ?? []
    }

    private func state(_ f: Folder) -> some View {
        Section {
            Item(f.stateText.sentence, labelOf("type_", f.type).sentence) { Badge(f.tone) }
            if let error = f.error.nonEmpty { Text(error).foregroundStyle(Color.bad) }
            if f.receiveOnlyChanges > 0 { Text(tr("local_changes", f.receiveOnlyChanges)).foregroundStyle(Color.quiet) }
            if let held = f.heldFiles, held > 0 {
                let limit = f.sizeLimit ?? 0
                Text(limit > 0 ? tr("held_files", held, size(limit)) : tr("held_files_peer", held)).foregroundStyle(Color.runic)
            }
            if f.type != "vault", let place = Place(path: f.path) {
                Button { openURL(place.filesURL) } label: {
                    HStack {
                        Item(tr("open_in_files"), place.text)
                        Image(systemName: "arrow.up.forward.app").foregroundStyle(Color.accent)
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func sharing(_ f: Folder) -> some View {
        let shared = f.devices ?? []
        let others = (device.peers ?? []).filter { !shared.contains($0.id) }
        return Section {
            if shared.isEmpty { Text(tr("folder_shared_none")).foregroundStyle(Color.quiet) }
            ForEach(shared, id: \.self) { sid in
                Group {
                    if let p = device.peer(sid) {
                        PeerRow(peer: p)
                    } else {
                        Item(String(sid.prefix(7)), tr("unknown_device").sentence) { Badge("desktopcomputer", .quiet) }
                    }
                }
                .swipeActions { Button(tr("unshare")) { unsharing = sid }.tint(.bad) }
                .contextMenu { Button(tr("unshare"), systemImage: "minus.circle", role: .destructive) { unsharing = sid } }
            }
            if !others.isEmpty {
                Menu(tr("share_with_device")) {
                    ForEach(others) { p in
                        Button(p.title) {
                            Task {
                                await device.act("POST", "/folders/\(id)/devices", ["device": p.id],
                                                 done: tr("shared_done", f.title, p.title))
                            }
                        }
                    }
                }
                .foregroundStyle(Color.accent)
            }
        } header: {
            Title(tr("folder_shared_with"))
        }
    }

    @ViewBuilder private func deletions(_ f: Folder) -> some View {
        if f.pendingDeletions > 0 {
            Section {
                Text(tr("folder_deletions", f.pendingDeletions))
                Act(tr("folder_deletions_confirm")) { Task { await device.act("POST", "/folders/\(id)/confirm-deletions") } }
            } header: {
                Title(labelOf("problem_", "mass-deletion"))
            }
        }
    }

    @ViewBuilder private func errors(_ f: Folder) -> some View {
        if let errors = f.errors, !errors.isEmpty {
            Section {
                ForEach(errors, id: \.name) { e in
                    Item(e.name, [e.message, ago(e.time)].compactMap { $0 }.joined(separator: " · "), color: .bad)
                }
            } header: {
                Title(tr("errors_title"))
            }
        }
    }

    @ViewBuilder private var fileList: some View {
        if let list = files?.files, !list.isEmpty {
            Section {
                ForEach(list, id: \.name) { file in
                    let nodes = file.untrusted?.count ?? 0
                    let total = nodes + (file.trusted?.count ?? 0)
                    let kept = total == 0 ? tr("saved_nowhere") : tr("saved_on", total) + (nodes > 0 ? " " + tr("saved_nodes", nodes) : "")
                    Item(file.name, kept, color: total == 0 ? .bad : .quiet)
                }
                if files?.next.nonEmpty != nil, limit < 1000 { Act(tr("more")) { limit += 100 } }
            } header: {
                Title(tr("files_title"))
            }
        }
    }

    private func actions(_ f: Folder) -> some View {
        Menu {
            Button { Task { await device.act("POST", "/folders/\(id)/rescan", done: tr("rescan_requested")) } } label: {
                Label(tr("rescan"), systemImage: "arrow.triangle.2.circlepath")
            }
            Button { Task { await device.act("POST", "/folders/\(id)/" + (f.paused ? "resume" : "pause")) } } label: {
                Label(tr(f.paused ? "folder_resume" : "folder_pause"), systemImage: f.paused ? "play" : "pause")
            }
        } label: {
            Label(tr("more_actions"), systemImage: "ellipsis.circle")
        }
    }
}

/// Asks before a folder stops being shared with a device.
struct Unsharing: ViewModifier {
    @Environment(Device.self) private var device
    var folder: String
    var title: String
    @Binding var peer: String?

    func body(content: Content) -> some View {
        let who = peer.map { id in device.peer(id)?.title ?? String(id.prefix(7)) } ?? ""
        content.alert(tr("unshare_title", title, who), isPresented: Binding { peer != nil } set: { if !$0 { peer = nil } }) {
            Button(tr("unshare_confirm"), role: .destructive) {
                guard let id = peer else { return }
                Task {
                    await device.act("DELETE", "/folders/\(folder)/devices/\(id)", done: tr("unshared_done", title, who))
                }
            }
            Button(tr("cancel"), role: .cancel) {}
        } message: {
            Text(tr("unshare_text", who))
        }
    }
}

/// Where the folder's files are kept besides this phone, as one bar and its legend.
private struct BackupSection: View {
    var backup: Backup

    var body: some View {
        let parts: [(Int, Color, String)] = [
            (backup.onTrusted, .good, tr("backup_trusted", backup.onTrusted)),
            (backup.onNodesOnly, .accent, tr("backup_nodes_only", backup.onNodesOnly)),
            (backup.nowhere, .bad, tr("backup_nowhere", backup.nowhere, size(backup.nowhereBytes))),
        ]
        Section {
            VStack(alignment: .leading, spacing: 10) {
                Text(tr(backup.nowhere == 0 && backup.files > 0 ? "backup_all" : "backup_files", backup.files, size(backup.bytes)))
                GeometryReader { g in
                    HStack(spacing: 0) {
                        ForEach(parts, id: \.2) { n, color, _ in
                            color.frame(width: backup.files > 0 ? g.size.width * CGFloat(n) / CGFloat(backup.files) : 0)
                        }
                    }
                }
                .frame(height: 10)
                .background(Color.tile)
                .clipShape(.capsule)
                .accessibilityHidden(true)
                ForEach(parts.filter { $0.0 > 0 }, id: \.2) { _, color, text in
                    HStack(spacing: 10) {
                        Circle().fill(color).frame(width: 10, height: 10)
                        Text(text).font(.subheadline).foregroundStyle(Color.quiet)
                    }
                }
            }
            .padding(.vertical, 4)
        } header: {
            Title(tr("backup_title"))
        }
    }
}

/// A conflict copy and the file it conflicts with, and the three choices.
private struct ConflictCard: View {
    @Environment(Device.self) private var device
    var folder: String
    var conflict: Conflict
    var resolved: () async -> Void

    var body: some View {
        let unknown = tr("unknown_device")
        Section {
            Item(conflict.original, tr("conflict_text")) { Badge("exclamationmark.triangle", .bad) }
            VStack(alignment: .leading, spacing: 4) {
                Text(conflict.originalExists
                    ? tr("conflict_original", size(conflict.originalSize ?? 0), date(conflict.originalModified), conflict.originalBy.nonEmpty ?? unknown)
                    : tr("conflict_original_gone"))
                Text(tr("conflict_copy", size(conflict.size), date(conflict.modified), conflict.by.nonEmpty ?? unknown))
            }
            .font(.subheadline)
            HStack {
                keep("original")
                keep("conflict")
                keep("both")
            }
            .buttonStyle(.bordered)
        } header: {
            Title(labelOf("problem_", "conflict"))
        }
    }

    private func keep(_ what: String) -> some View {
        Button {
            Task {
                do {
                    let answer = try await device.send("POST", "/conflicts/resolve", ["folder": folder, "name": conflict.name, "keep": what])
                    let kept = try JSONDecoder().decode([String: String].self, from: answer)["kept"] ?? ""
                    device.message = tr(what == "both" ? "kept_both" : "kept", kept)
                } catch {
                    device.message = friendly(error)
                }
                await resolved()
            }
        } label: {
            Text(tr("keep_" + what)).frame(maxWidth: .infinity)
        }
    }
}
