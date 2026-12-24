import SwiftUI

/// This phone, its mobile data, and the application (D47).
struct SettingsScreen: View {
    @Environment(Device.self) private var device
    @Environment(\.openURL) private var openURL

    var body: some View {
        Page(title: tr("tab_settings")) {
            if let s = device.status {
                Section {
                    CopyID(title: s.name, detail: tr("device_id", String(s.deviceId.prefix(9)) + "…"), id: s.deviceId)
                } header: {
                    Title(tr("this_device"))
                }
                if let data = s.mobileData { mobileData(data) }
            }
            Section {
                Item(tr("background_title"), tr("background_ios"))
            }
            Section {
                Button { openURL(URL(string: UIApplication.openSettingsURLString)!) } label: {
                    Item(tr("permissions_title"), tr("permissions_ios"))
                }
                .buttonStyle(.plain)
            }
            Section {
                Item(tr("version_title"), device.status?.version)
                NavigationLink(value: Route.licenses) { Item(tr("licenses_title"), tr("licenses_text")) }
            } header: {
                Title(tr("about_title"))
            }
        }
    }

    /// This month's mobile data and the monthly cap (D33).
    private func mobileData(_ data: MobileData) -> some View {
        let current = data.cap ?? 0
        let caps = Set([0, 500_000_000, 1_000_000_000, 2_000_000_000, 5_000_000_000, 10_000_000_000, current]).sorted()
        let month = (try? Date(data.month + "-01T12:00:00Z", strategy: .iso8601))?
            .formatted(.dateTime.month(.wide).year().locale(french)) ?? data.month
        return Section {
            let reached = data.capReached == true
            Item(tr("mobile_data_used", size(data.used), month), reached ? tr("mobile_data_reached") : nil, color: .bad)
            Picker(tr("mobile_data_cap_title"), selection: Binding { current } set: { cap in
                Task { await device.act("POST", "/mobile-data", ["cap": cap]) }
            }) {
                ForEach(caps, id: \.self) { Text($0 == 0 ? tr("mobile_data_no_cap") : size($0)).tag($0) }
            }
        } header: {
            Title(tr("mobile_data"))
        } footer: {
            Text(tr("mobile_data_cap_text")).foregroundStyle(Color.quiet)
        }
    }
}

/// This software's license, then those of what it contains (NOTICES).
struct LicensesScreen: View {
    /// One text a paragraph: a single one of that length would not be drawn.
    private let paragraphs = ["LICENSE", "NOTICES"].flatMap { name -> [String] in
        guard let url = Bundle.main.url(forResource: name, withExtension: nil),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return text.components(separatedBy: "\n\n")
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                ForEach(Array(paragraphs.enumerated()), id: \.offset) { Text($1).font(.footnote.monospaced()) }
            }
            .padding()
        }
        .foregroundStyle(Color.ink)
        .background(Color.page)
        .navigationTitle(tr("licenses_title"))
        .navigationBarTitleDisplayMode(.inline)
    }
}
