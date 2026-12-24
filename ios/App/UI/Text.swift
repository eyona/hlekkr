import Foundation

// The texts are in Localizable.xcstrings, in French, under the names the
// Android application gives them (res/values/strings.xml).

/// French whatever the phone's language, as the texts are.
let french = Locale(identifier: "fr")

/// A text by its name, with its arguments; a number chooses its plural.
func tr(_ name: String, _ arguments: CVarArg...) -> String {
    let text = Bundle.main.localizedString(forKey: name, value: nil, table: nil)
    return arguments.isEmpty ? text : String(format: text, locale: french, arguments: arguments)
}

/// The label of an API value (folder state, problem kind, trust…); the value
/// itself when unknown. mobile/ios_test.go checks that every problem kind of
/// the core has one.
func labelOf(_ prefix: String, _ value: String) -> String {
    let name = prefix + value.replacingOccurrences(of: "-", with: "_")
    let text = tr(name)
    return text == name ? value : text
}

/// A size in decimal units, as operators bill data and as iOS shows sizes.
func size(_ bytes: Int64) -> String {
    bytes.formatted(.byteCount(style: .file, spellsOutZero: false).locale(french))
}

/// An RFC 3339 time from the core, nil if absent.
func instant(_ iso: String?) -> Date? {
    guard let iso = iso.nonEmpty else { return nil }
    // To the second: Go writes up to nine decimals.
    let whole = iso.replacing(/\.\d+/, with: "")
    return try? Date(whole, strategy: .iso8601)
}

/// "il y a 5 min", "hier", "le 3 déc. 2026" for a time from the core.
func ago(_ iso: String?, now: Date = .now) -> String? {
    guard let t = instant(iso) else { return nil }
    let minutes = Int(now.timeIntervalSince(t) / 60)
    switch minutes {
    case ..<1: return tr("ago_now")
    case ..<60: return tr("ago_minutes", minutes)
    case ..<(24 * 60): return tr("ago_hours", minutes / 60)
    case ..<(48 * 60): return tr("ago_yesterday")
    case ..<(7 * 24 * 60): return tr("ago_days", minutes / (24 * 60))
    default: return tr("ago_date", t.formatted(.dateTime.day().month().year().locale(french)))
    }
}

/// A short date and time for a time from the core.
func date(_ iso: String?) -> String {
    instant(iso)?.formatted(Date.FormatStyle(date: .numeric, time: .shortened).locale(french)) ?? ""
}

/// An error from the core, said in words: the core's messages are English
/// and technical; the ones a person can act on get a sentence of their own.
func friendly(_ error: Error) -> String {
    let raw = error.localizedDescription
    if raw.contains("pairing refused") { return tr("err_pairing_refused") }
    if raw.contains("invalid pairing payload") { return tr("err_payload") }
    if raw.contains("cannot reach") { return tr("err_unreachable", Runtime.brand.displayName) }
    return tr("err_generic", raw)
}

extension String {
    /// With its first letter as a capital, the others as they are.
    var sentence: String { prefix(1).uppercased() + dropFirst() }
}
