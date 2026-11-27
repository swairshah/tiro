import AppKit
import ApplicationServices
import ScreenCaptureKit
import SwiftUI

enum Debug {
    /// TIRO_CAPTURABLE=1 lets Tiro's floating windows appear in screenshots (for demos).
    static let capturable = ProcessInfo.processInfo.environment["TIRO_CAPTURABLE"] == "1"
    private static let logging = ProcessInfo.processInfo.environment["TIRO_DEBUG"] == "1"

    /// Also written to ~/Library/Logs/Tiro.log, for reading without Console.
    static let file = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Tiro.log")

    static func log(_ message: @autoclosure () -> String) {
        guard logging else { return }
        let line = message()
        NSLog("[Tiro] %@", line)
        let stamped = Data("\(Date().formatted(.iso8601)) \(line)\n".utf8)
        if let handle = try? FileHandle(forWritingTo: file) {
            handle.seekToEndOfFile()
            handle.write(stamped)
            try? handle.close()
        } else {
            try? stamped.write(to: file)
        }
    }
}

enum Permission: String, CaseIterable, Identifiable {
    case accessibility, screenRecording

    var id: String { rawValue }

    var title: String {
        switch self {
        case .accessibility: return "Accessibility"
        case .screenRecording: return "Screen recording"
        }
    }

    var why: String {
        switch self {
        case .accessibility: return "hear its keys, read the page's address and your selection"
        case .screenRecording: return "keep a picture of the page with each note"
        }
    }

    var isGranted: Bool {
        switch self {
        case .accessibility: return AXIsProcessTrusted()
        case .screenRecording: return CGPreflightScreenCaptureAccess()
        }
    }

    /// macOS has shown its own dialog for this one, now or on an earlier launch.
    var wasAsked: Bool { UserDefaults.standard.bool(forKey: "asked.\(rawValue)") }

    @MainActor private static var asked: Set<Permission> = []

    /// The first time, macOS's own dialog: it's what puts Tiro in the list in System Settings.
    /// After that the dialog won't come back, so go straight to the list.
    @MainActor
    func allow() {
        let first = Self.asked.insert(self).inserted && !wasAsked
        UserDefaults.standard.set(true, forKey: "asked.\(rawValue)")
        switch self {
        case .accessibility:
            if first {
                _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
            } else {
                open("Privacy_Accessibility")
            }
        case .screenRecording:
            guard !CGRequestScreenCaptureAccess() else { return }
            // The request alone doesn't always put Tiro in the list; trying to look does.
            Task {
                do { _ = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true) } catch { Debug.log("screen recording: \(error)") }
                if !first { open("Privacy_ScreenCapture") }
            }
        }
    }

    private func open(_ pane: String) {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!)
    }
}

extension NSScreen {
    /// The screen under a point (AppKit coordinates), or the nearest one.
    static func containing(_ p: CGPoint) -> NSScreen? {
        func distance(_ r: CGRect) -> CGFloat {
            let dx = max(r.minX - p.x, 0, p.x - r.maxX), dy = max(r.minY - p.y, 0, p.y - r.maxY)
            return dx * dx + dy * dy
        }
        return screens.first { $0.frame.contains(p) } ?? screens.min { distance($0.frame) < distance($1.frame) }
    }

    var displayID: CGDirectDisplayID {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? CGMainDisplayID()
    }

    /// AppKit (origin bottom-left of the first screen) ↔ Core Graphics (origin top-left).
    static func flip(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x, y: (screens.first?.frame.height ?? 0) - p.y) }
}

@MainActor
enum AppIcons {
    private static var cache: [String: NSImage] = [:]

    static func icon(bundle: String?) -> NSImage? {
        guard let bundle else { return nil }
        if let hit = cache[bundle] { return hit }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) else { return nil }
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        cache[bundle] = icon
        return icon
    }
}
