import SwiftUI

// The style of the author's site (D47), as in the Android application
// (ui/Theme.kt): Gruvbox, dark or light as the phone is set, yellow for what
// acts, orange for the runes.

extension Color {
    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { UIColor(rgb: $0.userInterfaceStyle == .dark ? dark : light) })
    }

    static let page = Color(light: 0xF9F5D7, dark: 0x282828)
    static let card = Color(light: 0xFCFAEE, dark: 0x32302F)
    static let tile = Color(light: 0xEFE9D4, dark: 0x3C3836)
    static let line = Color(light: 0xE6DFC8, dark: 0x3C3836)
    static let ink = Color(light: 0x4F3829, dark: 0xEBDBB2)
    static let quiet = Color(light: 0x6F6156, dark: 0xA89984)
    static let accent = Color(light: 0x946000, dark: 0xFABD2F)
    static let onAccent = Color(light: 0xF9F5D7, dark: 0x282828)
    static let runic = Color(light: 0x9A4A08, dark: 0xFE8019)
    static let good = Color(light: 0x3F6650, dark: 0x8EC07C)
    static let bad = Color(light: 0x9D0006, dark: 0xFC7A68)
    // The stone of the home screen: its rings and its runes.
    static let ring = Color(light: 0xBDAE93, dark: 0x504945)
    static let rune = Color(light: 0x928374, dark: 0x7C6F64)
}

private extension UIColor {
    convenience init(rgb: UInt32) {
        self.init(red: CGFloat(rgb >> 16 & 0xFF) / 255, green: CGFloat(rgb >> 8 & 0xFF) / 255,
                  blue: CGFloat(rgb & 0xFF) / 255, alpha: 1)
    }
}

/// What a state means to the person: the color and the icon it gets
/// everywhere: safe in aqua, moving in yellow, a warning in orange, an error
/// in red.
enum Tone {
    case good, busy, attention, bad, idle

    var color: Color {
        switch self {
        case .good: .good
        case .busy: .accent
        case .attention: .runic
        case .bad: .bad
        case .idle: .quiet
        }
    }

    var symbol: String {
        switch self {
        case .good: "checkmark"
        case .busy: "arrow.triangle.2.circlepath"
        case .attention: "exclamationmark.triangle"
        case .bad: "exclamationmark.circle"
        case .idle: "wifi.slash"
        }
    }
}

/// Latin letters in Elder Futhark, as on the site: a decoration, never the
/// only way something is said. Accents go; anything else is a separator.
func runes(_ text: String) -> String {
    var out = ""
    for c in text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased() {
        if let r = futhark[c] {
            out.append(r)
        } else if !out.isEmpty, out.last != "᛫" {
            out.append("᛫")
        }
    }
    return out.last == "᛫" ? String(out.dropLast()) : out
}

private let futhark: [Character: Character] = [
    "a": "ᚨ", "b": "ᛒ", "c": "ᚲ", "d": "ᛞ", "e": "ᛖ", "f": "ᚠ", "g": "ᚷ", "h": "ᚺ", "i": "ᛁ",
    "j": "ᛃ", "k": "ᚲ", "l": "ᛚ", "m": "ᛗ", "n": "ᚾ", "o": "ᛟ", "p": "ᛈ", "q": "ᚲ", "r": "ᚱ",
    "s": "ᛊ", "t": "ᛏ", "u": "ᚢ", "v": "ᚹ", "w": "ᚹ", "x": "ᛉ", "y": "ᛃ", "z": "ᛉ",
    "0": "ᛟ", "1": "ᛁ", "2": "ᛏ", "3": "ᚦ", "4": "ᚠ", "5": "ᚠ", "6": "ᛊ", "7": "ᛊ", "8": "ᛖ", "9": "ᚾ",
]
