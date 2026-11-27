import AppKit

/// macOS's own screenshot shortcut, borrowed while a note is open. The system handles it before
/// any app sees the keys, so the only way to have ⌘⇧4 is to switch macOS's off for a while (as
/// window switchers do for ⌘⇥) and switch it back on after. If Tiro ends without putting it
/// back, the next launch does.
@MainActor
enum SystemShortcut {
    /// "Save picture of selected area as a file" in Keyboard Shortcuts › Screenshots.
    private static let selectedArea: Int32 = 30
    private static let borrowedKey = "systemShortcut.borrowed"

    private(set) static var isBorrowed = false
    /// Whether macOS's own is switched on.
    static var isOn: Bool { CGSIsSymbolicHotKeyEnabled(selectedArea) }

    static func borrow() {
        guard !isBorrowed, CGSIsSymbolicHotKeyEnabled(selectedArea) else { return }
        guard CGSSetSymbolicHotKeyEnabled(selectedArea, false) == .success else { return }
        isBorrowed = true
        UserDefaults.standard.set(true, forKey: borrowedKey)
        Debug.log("borrowed ⌘⇧4 from macOS")
    }

    static func giveBack() {
        guard isBorrowed || UserDefaults.standard.bool(forKey: borrowedKey) else { return }
        _ = CGSSetSymbolicHotKeyEnabled(selectedArea, true)
        isBorrowed = false
        UserDefaults.standard.removeObject(forKey: borrowedKey)
        Debug.log("gave ⌘⇧4 back to macOS")
    }
}

@_silgen_name("CGSIsSymbolicHotKeyEnabled")
private func CGSIsSymbolicHotKeyEnabled(_ hotKey: Int32) -> Bool

@_silgen_name("CGSSetSymbolicHotKeyEnabled")
private func CGSSetSymbolicHotKeyEnabled(_ hotKey: Int32, _ isEnabled: Bool) -> CGError
