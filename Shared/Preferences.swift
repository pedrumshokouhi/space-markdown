import AppKit

/// Settings shared by the app and the Quick Look extension through their App Group.
enum Preferences {
    static let suite = "RMZ2B524CF.com.pedrumshokouhi.spacemarkdown"
    static let store = UserDefaults(suiteName: suite) ?? .standard

    enum Key {
        static let appearance = "appearance"      // system, light, dark
        static let font = "font"                  // sans, serif, mono
        static let width = "width"                // narrow, normal, full
        static let textSize = "textSize"
        static let hardBreaks = "hardBreaks"
        static let smartQuotes = "smartQuotes"
        static let remoteImages = "remoteImages"
        static let showOutline = "showOutline"
        static let showSource = "showSource"
    }

    static var textSize: Int {
        get {
            let value = store.integer(forKey: Key.textSize)
            return value == 0 ? 16 : min(28, max(11, value))
        }
        set { store.set(min(28, max(11, newValue)), forKey: Key.textSize) }
    }

    static var remoteImages: Bool { store.bool(forKey: Key.remoteImages) }

    static var appearance: NSAppearance? {
        switch store.string(forKey: Key.appearance) {
        case "light": NSAppearance(named: .aqua)
        case "dark": NSAppearance(named: .darkAqua)
        default: nil
        }
    }

    /// The options object the page understands.
    static var pageOptions: [String: Any] {
        [
            "textSize": textSize,
            "font": store.string(forKey: Key.font) ?? "sans",
            "width": store.string(forKey: Key.width) ?? "normal",
            "hardBreaks": store.bool(forKey: Key.hardBreaks),
            "smartQuotes": store.bool(forKey: Key.smartQuotes),
            "remoteImages": remoteImages,
        ]
    }
}
