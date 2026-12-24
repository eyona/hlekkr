import SwiftUI

// Pairing (SPEC.md §5). A person "adds a device": either this phone scans
// the code another device shows, or it shows one for another device to scan.

/// One of this application's codes.
struct Code: Equatable {
    enum Kind: String { case pair, join }

    var text: String
    var kind: Kind
    /// The device that made it.
    var id: String

    init?(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let c = URLComponents(string: text), c.scheme == Runtime.brand.urlScheme,
              let kind = c.host.flatMap(Kind.init), let id = c.queryItems?.first(where: { $0.name == "id" })?.value.nonEmpty
        else { return nil }
        self.text = text
        self.kind = kind
        self.id = id
    }

    /// The start of the ID, as the CLI shows it: "PD4E-X3".
    var who: String {
        let label = LocalDiscovery.label(id)
        return label.prefix(4) + "-" + label.dropFirst(4).prefix(2)
    }
}

struct AddDeviceScreen: View {
    var body: some View {
        Page(title: tr("add_device")) {
            Bare { Text(tr("add_intro")).padding(.horizontal, 20) }
            Section {
                NavigationLink(value: Route.scan) {
                    Item(tr("add_scan"), tr("add_scan_text")) { Badge("qrcode.viewfinder", .good, side: 48) }
                }
            }
            Section {
                NavigationLink(value: Route.showCode) {
                    Item(tr("add_show"), tr("add_show_text")) { Badge("qrcode", .quiet, side: 48) }
                }
            }
        }
    }
}

struct ScanScreen: View {
    @Environment(Navigation.self) private var nav
    @State private var notOurs = false
    @State private var text = ""

    var body: some View {
        let brand = Runtime.brand
        Page(title: tr("scan_title")) {
            Bare {
                VStack(spacing: 16) {
                    Scanner { code in
                        if let c = Code(code) { nav.replace(.join(c.text, ask: c.kind == .join)) } else { notOurs = true }
                    }
                    Text(tr(notOurs ? "scan_not_ours" : "scan_hint", brand.displayName))
                        .font(.headline)
                        .foregroundStyle(notOurs ? Color.runic : Color.ink)
                    Text(tr("scan_where", brand.displayName, brand.cli)).font(.subheadline).foregroundStyle(Color.quiet)
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
            }
            Section {
                TextField(tr("pair_paste"), text: $text, axis: .vertical)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                if !text.isEmpty {
                    if let c = Code(text) {
                        Act(tr("next")) { nav.replace(.join(c.text, ask: c.kind == .join)) }
                    } else {
                        Text(tr("scan_not_ours", brand.displayName)).font(.subheadline).foregroundStyle(Color.runic)
                    }
                }
            } header: {
                Title(tr("scan_type"))
            }
        }
    }
}

/// Uses a code: joins the group of the device that showed a "pair" code, or
/// adds the device that showed a "join" code. A link opened from elsewhere
/// asks first; a "pair" code just scanned starts at once.
struct JoinScreen: View {
    private enum Phase {
        case ask, working
        case done(PairResult)
        case failed(Error)
    }

    @Environment(Device.self) private var device
    @Environment(Navigation.self) private var nav
    private let code: Code?
    @State private var phase: Phase
    @State private var grant = Grant()

    init(code: String, ask: Bool) {
        self.code = Code(code)
        _phase = State(initialValue: ask ? .ask : .working)
    }

    var body: some View {
        Page(title: tr(code?.kind == .join ? "adopt_title" : "join_title")) {
            if let code {
                switch phase {
                case .ask: ask(code)
                case .working: working(code)
                case .done(let r): done(code, r)
                case .failed(let e): failed(e)
                }
            } else {
                Bare { Outcome(symbol: Tone.bad.symbol, color: .bad, title: tr("err_payload")) }
            }
        }
    }

    @ViewBuilder private func ask(_ code: Code) -> some View {
        let join = code.kind == .join
        Bare {
            Outcome(symbol: "desktopcomputer", color: .good, title: tr(join ? "adopt_ask" : "join_ask", code.who),
                    text: tr(join ? "adopt_ask_text" : "join_ask_text"))
        }
        if join { GrantSections(grant: $grant) }
        Bare { Button(tr(join ? "adopt" : "join")) { phase = .working }.buttonStyle(Primary()) }
    }

    private func working(_ code: Code) -> some View {
        Bare {
            VStack(spacing: 16) {
                ProgressView().controlSize(.large)
                Text(tr("joining", code.who)).font(.title2.weight(.heavy))
                Text(tr("joining_text")).foregroundStyle(Color.quiet)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 48)
        }
        .task {
            var body: [String: Any] = ["payload": code.text]
            if code.kind == .join { body.merge(grant.body) { $1 } }
            // Not this task's: leaving the screen does not undo a pairing.
            let pairing = Task { try await device.pair(body, with: code.id) }
            do { phase = .done(try await pairing.value) } catch { phase = .failed(error) }
        }
    }

    @ViewBuilder private func done(_ code: Code, _ r: PairResult) -> some View {
        let line = r.already == true ? tr("paired_already")
            : code.kind == .join ? tr("adopted_text", labelOf("trust_", r.trust ?? ""))
            : tr("paired_text", labelOf("trust_", r.selfTrust ?? ""))
        Bare { Outcome(symbol: "checkmark", color: .good, title: tr("paired_with", r.name.nonEmpty ?? code.who), text: line) }
        let offered = (device.status?.offered ?? []).filter { $0.device == r.device }
        if !offered.isEmpty {
            Section {
                ForEach(offered) { o in
                    HStack {
                        Item(o.title) { Badge("folder", .good) }
                        Button(tr("accept")) { nav.replace(.accept(o.id)) }.buttonStyle(.bordered)
                    }
                }
            } header: {
                Title(tr("offered_title"))
            }
        }
        Bare { Button(tr("done")) { nav.home() }.buttonStyle(Primary()) }
    }

    private func failed(_ error: Error) -> some View {
        Bare {
            VStack(spacing: 16) {
                Outcome(symbol: Tone.bad.symbol, color: .bad, title: tr("pair_failed"), text: friendly(error))
                Text(error.localizedDescription).font(.footnote.monospaced()).foregroundStyle(Color.quiet)
                Button(tr("retry")) { phase = .working }.buttonStyle(Primary())
                Act(tr("scan_again")) { nav.replace(.scan) }.buttonStyle(.borderless)
            }
        }
    }
}

/// What a new device gets: trusted or not, and which folders.
struct Grant {
    var trust = "trusted"
    var folders: Set<String> = []

    var body: [String: Any] { ["trust": trust, "folders": Array(folders)] }
}

private struct GrantSections: View {
    @Environment(Device.self) private var device
    @Binding var grant: Grant

    var body: some View {
        Section {
            Picker(tr("grant_trust"), selection: $grant.trust) {
                Text(tr("trust_trusted_short")).tag("trusted")
                Text(tr("trust_untrusted_short")).tag("untrusted")
            }
            .pickerStyle(.segmented)
        } header: {
            Title(tr("grant_trust"))
        } footer: {
            Text(tr(grant.trust == "trusted" ? "grant_trusted_text" : "grant_untrusted_text")).foregroundStyle(Color.quiet)
        }
        let own = (device.folders ?? []).filter { $0.type != "vault" }
        if !own.isEmpty {
            Section {
                ForEach(own) { f in Check(title: f.title, on: $grant.folders.contains(f.id)) }
            } header: {
                Title(tr("grant_folders"))
            }
        }
    }
}

struct ShowCodeScreen: View {
    @Environment(Device.self) private var device
    @Environment(Navigation.self) private var nav
    @State private var grant = Grant()
    @State private var code: PairingCode?
    @State private var paired: String?

    var body: some View {
        Page(title: tr("add_show")) {
            if let paired {
                Bare { Outcome(symbol: "checkmark", color: .good, title: tr("code_used", paired), text: tr("code_used_text")) }
                Bare { Button(tr("done")) { nav.home() }.buttonStyle(Primary()) }
            } else if let code {
                Bare { ShownCode(code: code) { self.code = nil } }
            } else {
                Bare { Text(tr("show_intro")).padding(.horizontal, 20) }
                GrantSections(grant: $grant)
                Bare { Button(tr("pair_show")) { Task { await show() } }.buttonStyle(Primary()) }
            }
        }
        .onChange(of: device.paired) { _, e in
            if code != nil, let e { paired = e.name.nonEmpty ?? String((e.device ?? "").prefix(7)) }
        }
        // The code is single-use and short-lived: cancelled when leaving.
        .onDisappear { if code != nil, paired == nil { Task { try? await device.send("DELETE", "/pairing") } } }
    }

    private func show() async {
        do {
            let answer = try await device.send("POST", "/pairing", grant.body.merging(["kind": "pair"]) { $1 })
            code = try JSONDecoder().decode(PairingCode.self, from: answer)
        } catch {
            device.message = friendly(error)
        }
    }
}

/// The code, large, on a bright screen, with the time it has left.
struct ShownCode: View {
    @Environment(Device.self) private var device
    var code: PairingCode
    var again: () -> Void

    @State private var brightness: CGFloat?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { time in
            let left = max(0, Int(instant(code.expires)?.timeIntervalSince(time.date) ?? 0))
            VStack(spacing: 16) {
                if let rows = code.qr?.rows { QrCode(rows: rows).accessibilityLabel(tr("code_description")) }
                Text(left == 0 ? tr("code_expired") : tr("code_left", String(format: "%d:%02d", left / 60, left % 60)))
                    .font(.headline)
                    .foregroundStyle(left == 0 ? Color.bad : Color.ink)
                Text(tr("code_text")).font(.subheadline).foregroundStyle(Color.quiet)
                if left == 0 {
                    Button(tr("code_new"), action: again).buttonStyle(Primary())
                } else {
                    Button(tr("copy_link"), systemImage: "doc.on.doc") {
                        // A secret: on this phone only, and gone with the code.
                        UIPasteboard.general.setItems([[UIPasteboard.typeAutomatic: code.payload]],
                                                      options: [.localOnly: true, .expirationDate: instant(code.expires) ?? .now])
                        device.message = tr("copied")
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(Color.accent)
                }
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
        }
        // Full brightness while the code is shown: a camera reads it better.
        .onAppear {
            brightness = UIScreen.main.brightness
            UIScreen.main.brightness = 1
        }
        .onDisappear { if let brightness { UIScreen.main.brightness = brightness } }
    }
}
