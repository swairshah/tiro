import AppKit
import TiroCore

/// A window on screen, as the window server sees it (no accessibility needed).
struct WindowInfo: Equatable, Sendable {
    var id: CGWindowID
    var pid: pid_t
    /// Core Graphics coordinates.
    var frame: CGRect
    var title: String?
    var owner: String?
    var bundle: String?

    /// The frontmost ordinary window under a point (Core Graphics coordinates), not counting
    /// Tiro's own and things that float above everything.
    static func under(_ point: CGPoint) -> WindowInfo? {
        all().first { $0.frame.contains(point) }
    }

    /// An app's windows, frontmost first.
    static func windows(of pid: pid_t) -> [WindowInfo] { all().filter { $0.pid == pid } }

    /// The front app's front window, for notes started away from the cursor.
    static func front() -> WindowInfo? {
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return nil }
        return all().first { $0.pid == pid }
    }

    private static func all() -> [WindowInfo] {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.compactMap { info in
            guard info[kCGWindowLayer as String] as? Int == 0,
                  let pid = info[kCGWindowOwnerPID as String] as? pid_t, pid != getpid(),
                  let id = info[kCGWindowNumber as String] as? CGWindowID,
                  (info[kCGWindowAlpha as String] as? Double ?? 1) > 0.05,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds), frame.width > 80, frame.height > 60 else { return nil }
            let app = NSRunningApplication(processIdentifier: pid)
            let title = info[kCGWindowName as String] as? String
            return WindowInfo(id: id, pid: pid, frame: frame, title: title?.isEmpty == true ? nil : title,
                              owner: app?.localizedName ?? info[kCGWindowOwnerName as String] as? String, bundle: app?.bundleIdentifier)
        }
    }

    /// What's known about the place before anything slower has been asked.
    var source: NoteSource { NoteSource(kind: .app, app: owner, bundle: bundle, window: title) }
}
