import AppKit
import Combine
import TiroCore

/// Settings, kept in UserDefaults. The library folder's key is also read by the command line.
@MainActor
final class Preferences: ObservableObject {
    enum Appearance: String, CaseIterable {
        case system = "System"
        case light = "Light"
        case dark = "Dark"

        var nsAppearance: NSAppearance? {
            switch self {
            case .system: return nil
            case .light: return NSAppearance(named: .aqua)
            case .dark: return NSAppearance(named: .darkAqua)
            }
        }
    }

    static let shared = Preferences()
    private let defaults = UserDefaults.standard

    static let defaultChord: ModifierKeys = [.rightShift, .rightOption]

    @Published var chord: ModifierKeys { didSet { defaults.set(Int(chord.rawValue), forKey: "chord") } }
    /// Keep a picture of the window.
    @Published var keepPicture: Bool { didSet { defaults.set(keepPicture, forKey: "capture.picture") } }
    /// Keep the page's text, and the words read off the picture, so search finds them.
    @Published var keepText: Bool { didSet { defaults.set(keepText, forKey: "capture.text") } }
    /// Ask the browser itself for the author and date (needs its "JavaScript from Apple Events").
    @Published var askBrowser: Bool { didSet { defaults.set(askBrowser, forKey: "capture.browser") } }
    /// While a note is open, Hearsay's key talks into it instead of typing at the cursor.
    @Published var dictateWithHearsay: Bool { didSet { defaults.set(dictateWithHearsay, forKey: "voice.hearsay") } }
    /// How big notes and pages read in the library.
    @Published var textSize: TextSize { didSet { defaults.set(textSize.rawValue, forKey: "library.textSize") } }

    enum TextSize: String, CaseIterable {
        case small = "Small", regular = "Default", large = "Large", larger = "Larger"

        var scale: CGFloat {
            switch self {
            case .small: return 0.9
            case .regular: return 1
            case .large: return 1.15
            case .larger: return 1.3
            }
        }
    }

    /// Follow macOS, or keep light / dark.
    @Published var appearance: Appearance {
        didSet {
            defaults.set(appearance.rawValue, forKey: "appearance")
            NSApp?.appearance = appearance.nsAppearance
        }
    }

    private init() {
        chord = (defaults.object(forKey: "chord") as? Int).map { ModifierKeys(rawValue: UInt64($0)) } ?? Self.defaultChord
        keepPicture = defaults.object(forKey: "capture.picture") as? Bool ?? true
        keepText = defaults.object(forKey: "capture.text") as? Bool ?? true
        askBrowser = defaults.object(forKey: "capture.browser") as? Bool ?? false
        dictateWithHearsay = defaults.object(forKey: "voice.hearsay") as? Bool ?? true
        appearance = defaults.string(forKey: "appearance").flatMap(Appearance.init(rawValue:)) ?? .system
        textSize = defaults.string(forKey: "library.textSize").flatMap(TextSize.init(rawValue:)) ?? .regular
    }
}
