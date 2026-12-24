import SwiftUI

/// A page of rows on cards, in the application's colors.
struct Page<Content: View>: View {
    var title: String
    @ViewBuilder var content: Content

    var body: some View {
        List { content.listRowBackground(Color.card).listRowSeparatorTint(.line) }
            .scrollContentBackground(.hidden)
            .background(Color.page)
            .foregroundStyle(Color.ink)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
    }
}

/// An icon on a rounded square: what a row is about, or its state.
struct Badge: View {
    var symbol: String
    var color: Color
    var side: CGFloat = 36

    init(_ symbol: String, _ color: Color, side: CGFloat = 36) {
        self.symbol = symbol
        self.color = color
        self.side = side
    }

    init(_ tone: Tone) { self.init(tone.symbol, tone.color) }

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: side * 0.45, weight: .medium))
            .foregroundStyle(color)
            .frame(width: side, height: side)
            .background(Color.tile, in: .rect(cornerRadius: side * 0.25))
            .accessibilityHidden(true)
    }
}

/// One line of a card: an icon, a title, a second line.
struct Item<Icon: View>: View {
    var title: String
    var detail: String?
    var color: Color
    var icon: Icon

    init(_ title: String, _ detail: String? = nil, color: Color = .quiet, @ViewBuilder icon: () -> Icon) {
        self.title = title
        self.detail = detail
        self.color = color
        self.icon = icon()
    }

    var body: some View {
        HStack(spacing: 14) {
            icon
            VStack(alignment: .leading, spacing: 2) {
                Text(title).foregroundStyle(Color.ink)
                if let detail = detail.nonEmpty {
                    Text(detail).font(.subheadline).foregroundStyle(color)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .contentShape(.rect)
    }
}

extension Item where Icon == EmptyView {
    init(_ title: String, _ detail: String? = nil, color: Color = .quiet) {
        self.init(title, detail, color: color) { EmptyView() }
    }
}

/// A row that is chosen or not.
struct Check: View {
    var title: String
    var detail: String?
    @Binding var on: Bool

    var body: some View {
        Button { on.toggle() } label: {
            HStack {
                Item(title, detail)
                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(on ? Color.accent : Color.quiet)
                    .imageScale(.large)
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// The title above a card.
struct Title: View {
    var text: String

    init(_ text: String) { self.text = text }

    var body: some View { Text(text).foregroundStyle(Color.accent).textCase(nil) }
}

/// The button of what a page is for.
struct Primary: ButtonStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .fontWeight(.semibold)
            .frame(maxWidth: .infinity, minHeight: 50)
            .foregroundStyle(enabled ? Color.onAccent : Color.quiet)
            .background(enabled ? Color.accent : Color.tile, in: .capsule)
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}

/// An action on a card, in the accent, or in red when it takes something away.
struct Act: View {
    var title: String
    var role: ButtonRole?
    var action: () -> Void

    init(_ title: String, role: ButtonRole? = nil, action: @escaping () -> Void) {
        self.title = title
        self.role = role
        self.action = action
    }

    var body: some View {
        Button(title, role: role, action: action).foregroundStyle(role == .destructive ? Color.bad : Color.accent)
    }
}

/// A row of buttons, or a text, with no card under it.
struct Bare<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        content
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
    }
}

/// A large icon, a title and a sentence: the outcome of a step.
struct Outcome: View {
    var symbol: String
    var color: Color
    var title: String
    var text: String?

    var body: some View {
        VStack(spacing: 12) {
            Badge(symbol, color, side: 72)
            Text(title).font(.title2.weight(.heavy))
            if let text { Text(text).foregroundStyle(Color.quiet) }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.top, 24)
    }
}

// MARK: Network policy

/// A folder's network policy: Wi-Fi only, or any network up to a size per
/// file on mobile data (0: no limit).
struct NetworkPolicy: Hashable {
    var wifiOnly = false
    var maxSize: Int64 = 25_000_000

    var body: [String: Any] {
        ["network": wifiOnly ? "wifi-only" : "any", "mobileMaxFileSize": wifiOnly ? 0 : maxSize]
    }

    var text: String {
        if wifiOnly { return tr("net_wifi_only") }
        return maxSize == 0 ? tr("net_any") : tr("net_any_upto", size(maxSize))
    }

    /// The choices offered, with one made elsewhere.
    static func choices(with current: NetworkPolicy) -> [NetworkPolicy] {
        var sizes: [Int64] = [5_000_000, 25_000_000, 100_000_000]
        if !current.wifiOnly, current.maxSize > 0, !sizes.contains(current.maxSize) {
            sizes = (sizes + [current.maxSize]).sorted()
        }
        return [.init(wifiOnly: true, maxSize: 0)] + (sizes + [0]).map { .init(wifiOnly: false, maxSize: $0) }
    }
}

struct NetworkSection: View {
    @Binding var policy: NetworkPolicy

    var body: some View {
        Section {
            Picker(selection: Binding {
                policy.wifiOnly ? NetworkPolicy(wifiOnly: true, maxSize: 0) : policy
            } set: { policy = $0 }) {
                ForEach(NetworkPolicy.choices(with: policy), id: \.self) { Text($0.text).tag($0) }
            } label: {
                Text(tr("network_title"))
            }
            .pickerStyle(.navigationLink)
        } footer: {
            Text(tr("network_text")).foregroundStyle(Color.quiet)
        }
    }
}
