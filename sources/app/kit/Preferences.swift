import AppKit
import Combine
import TiroCore

/// Settings, kept in UserDefaults. The library folder's key is also read by the command line.
@MainActor
final class Preferences: ObservableObject {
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

    private init() {
        chord = (defaults.object(forKey: "chord") as? Int).map { ModifierKeys(rawValue: UInt64($0)) } ?? Self.defaultChord
        keepPicture = defaults.object(forKey: "capture.picture") as? Bool ?? true
        keepText = defaults.object(forKey: "capture.text") as? Bool ?? true
        askBrowser = defaults.object(forKey: "capture.browser") as? Bool ?? false
    }
}
