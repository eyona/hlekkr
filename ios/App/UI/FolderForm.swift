import SwiftUI

/// Where a folder is: a directory of the application's Documents, which the
/// Files application shows under the application's name.
///
/// Its path is given to the core from "~": the system moves an application's
/// data at will, at an update for one, and an absolute path would then lead
/// nowhere (D69).
struct Place: Equatable {
    /// From the Documents: "Notes", or "Notes/2026".
    var name: String

    init(name: String) { self.name = name }

    /// From a path the core gives; nil outside the Documents.
    init?(path: String) {
        guard let r = path.range(of: "/Documents/", options: .backwards), !path[r.upperBound...].isEmpty else { return nil }
        name = String(path[r.upperBound...])
    }

    /// For a folder so labelled, apart from the places taken.
    init(label: String, taken: [Place]) {
        var base = label.map { "/:\0".contains($0) ? "_" : String($0) }.joined()
            .trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCanonicalMapping
        // A leading dot would hide it in Files.
        while base.hasPrefix(".") { base.removeFirst() }
        if base.isEmpty { base = tr("folder_default") }
        let used = Set(taken.map { $0.name.lowercased() })
        name = base
        var n = 2
        while used.contains(name.lowercased()) {
            name = "\(base) \(n)"
            n += 1
        }
    }

    var corePath: String { "~/Documents/" + name }

    /// As people read it: "Sur mon iPhone › Hlekkr › Notes".
    var text: String {
        ([tr("files_root"), Runtime.brand.displayName] + name.split(separator: "/").map(String.init)).joined(separator: " › ")
    }

    /// Opens it in Files.
    var filesURL: URL {
        var c = URLComponents(url: URL.documentsDirectory.appending(path: name), resolvingAgainstBaseURL: false)!
        c.scheme = "shareddocuments"
        return c.url!
    }
}

/// A folder ID from its name (config.ValidFolderID), unique enough to share.
func newID(_ label: String) -> String {
    let plain = label.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased()
    let slug = plain.split { !("a"..."z").contains($0) && !("0"..."9").contains($0) }.joined(separator: "-").prefix(40)
    let tail = String((0..<5).map { _ in "abcdefghijklmnopqrstuvwxyz0123456789".randomElement()! })
    return (slug.isEmpty ? "dossier" : slug.trimmingCharacters(in: ["-"])) + "-" + tail
}

/// Accepts a folder offered by another device (`offered`: its ID) or creates
/// a new one to share. Accepting is one step: the options have sensible
/// defaults, shown in words and changed only if wanted.
struct FolderForm: View {
    @Environment(Device.self) private var device
    @Environment(Navigation.self) private var nav
    var offered: String?

    @State private var name = ""
    @State private var type = "sendreceive"
    @State private var chosen: Set<String> = []
    @State private var policy = NetworkPolicy()
    @State private var error: String?
    @State private var busy = false
    @State private var ignoring = false

    private var proposed: Offer? { device.status?.offered?.first { $0.id == offered } }
    /// An ignored folder can still be accepted (D45).
    private var offer: Offer? { proposed ?? device.status?.ignored?.first { $0.id == offered } }
    private var title: String { offered == nil ? name.trimmingCharacters(in: .whitespacesAndNewlines) : offer?.title ?? "" }
    private var place: Place { Place(label: title, taken: (device.folders ?? []).compactMap { Place(path: $0.path) }) }

    var body: some View {
        Page(title: offered == nil ? tr("folder_new") : tr("folder_accept_title", title)) {
            if offered != nil, offer == nil, !busy {
                // Accepted meanwhile, or withdrawn.
                Text(tr("offer_gone")).foregroundStyle(Color.quiet)
            } else {
                form
            }
        }
        .alert(tr("offer_ignore_title", title), isPresented: $ignoring) {
            Button(tr("offer_ignore_confirm"), role: .destructive) { Task { await ignore() } }
            Button(tr("cancel"), role: .cancel) {}
        } message: {
            Text(tr("offer_ignore_text"))
        }
    }

    @ViewBuilder private var form: some View {
        if let offer {
            let by = device.peer(offer.device)?.title ?? String(offer.device.prefix(7))
            Bare { Text(tr("folder_accept_text", by)).padding(.horizontal, 20) }
        } else if offered == nil {
            Section { TextField(tr("folder_label"), text: $name) } header: { Title(tr("folder_label")) }
        }
        Section {
            Item(title.isEmpty ? "…" : place.text) { Badge("folder", .quiet) }
        } header: {
            Title(tr("folder_path"))
        } footer: {
            Text(tr("folder_path_text")).foregroundStyle(Color.quiet)
        }
        if offered == nil {
            Section {
                if device.peers?.isEmpty != false { Text(tr("camera_no_device")).foregroundStyle(Color.quiet) }
                ForEach(device.peers ?? []) { p in
                    Check(title: p.title, detail: labelOf("trust_", p.trust), on: $chosen.contains(p.id))
                }
            } header: {
                Title(tr("folder_devices"))
            }
        }
        Section {
            Picker(tr("folder_type"), selection: $type) {
                ForEach(["sendreceive", "receiveonly", "sendonly"], id: \.self) { Text(labelOf("type_", $0).sentence).tag($0) }
            }
        } footer: {
            Text(tr("folder_type_" + type)).foregroundStyle(Color.quiet)
        }
        NetworkSection(policy: $policy)
        Section {
            Bare {
                VStack(spacing: 12) {
                    if let error { Text(error).foregroundStyle(Color.bad) }
                    Button(tr(offered == nil ? "folder_create" : "accept")) { Task { await create() } }
                        .buttonStyle(Primary())
                        .disabled(busy || title.isEmpty || (offered == nil && chosen.isEmpty))
                    if proposed != nil {
                        Act(tr("offer_ignore")) { ignoring = true }.buttonStyle(.borderless)
                    }
                }
            }
        }
    }

    private func create() async {
        busy = true
        error = nil
        defer { busy = false }
        let id = offered ?? newID(title)
        var body: [String: Any] = ["id": id, "path": place.corePath, "type": type]
        body.merge(policy.body) { $1 }
        if offered == nil {
            body["label"] = title
            body["devices"] = Array(chosen)
        }
        do {
            try await device.send("POST", "/folders", body)
            nav.replace(.folder(id))
        } catch {
            self.error = friendly(error)
        }
    }

    private func ignore() async {
        guard let offered else { return }
        let done = tr("offer_ignored", title)
        do {
            try await device.send("POST", "/offered/\(offered)/ignore")
            device.message = done
            nav.back()
        } catch {
            self.error = friendly(error)
        }
    }
}

extension Binding where Value == Set<String> {
    /// Whether the set holds `id`, to turn on and off.
    func contains(_ id: String) -> Binding<Bool> {
        Binding<Bool> { wrappedValue.contains(id) } set: { on in
            if on { wrappedValue.insert(id) } else { wrappedValue.remove(id) }
        }
    }
}
