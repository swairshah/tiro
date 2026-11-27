import Foundation

/// The folder of notes. Files are the truth: one folder per note, filed by day, so they can be
/// read, synced, grepped and backed up like anything else.
///
///     ~/Tiro/2026-11-25/1432-k7h2mx9p/note.md
///                                     screenshot.jpg
///                                     page.txt
///                                     screen.txt
public struct Library: Sendable {
    public let root: URL

    public init(root: URL) { self.root = root }

    // MARK: - Where

    public static let appID = "com.swair.tiro"
    public static let folderKey = "library.folder"

    /// TIRO_HOME, else the folder chosen in Settings, else ~/Tiro. The CLI looks in the same places.
    public static func standard(environment: [String: String] = ProcessInfo.processInfo.environment) -> Library {
        if let path = environment["TIRO_HOME"], !path.isEmpty {
            return Library(root: URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true))
        }
        if let path = CFPreferencesCopyAppValue(folderKey as CFString, appID as CFString) as? String, !path.isEmpty {
            return Library(root: URL(fileURLWithPath: path, isDirectory: true))
        }
        return Library(root: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Tiro", isDirectory: true))
    }

    /// Where the search index is kept; safe to delete, it's rebuilt from the files.
    public var indexURL: URL { root.appendingPathComponent(".tiro/index.sqlite") }

    /// The folder a note is filed in.
    public func folder(for note: Note) -> URL {
        // A note keeps the folder it was first filed in, even if the time zone has since changed.
        if let existing = existingFolder(id: note.id, on: When.dayName(note.createdAt)) { return existing }
        let c = Calendar.current.dateComponents([.hour, .minute], from: note.createdAt)
        return root
            .appendingPathComponent(When.dayName(note.createdAt), isDirectory: true)
            .appendingPathComponent(String(format: "%02d%02d-%@", c.hour ?? 0, c.minute ?? 0, note.id), isDirectory: true)
    }

    private func existingFolder(id: String, on day: String) -> URL? {
        let dayFolder = root.appendingPathComponent(day, isDirectory: true)
        let names = (try? FileManager.default.contentsOfDirectory(atPath: dayFolder.path)) ?? []
        if let name = names.first(where: { $0.hasSuffix("-" + id) }) { return dayFolder.appendingPathComponent(name, isDirectory: true) }
        return nil
    }

    /// Every note folder, found by its shape alone (nothing is read).
    public func noteFolders() -> [URL] {
        let fm = FileManager.default
        let days = (try? fm.contentsOfDirectory(atPath: root.path)) ?? []
        return days.filter(Self.looksLikeDay).sorted().flatMap { day -> [URL] in
            let dayFolder = root.appendingPathComponent(day, isDirectory: true)
            let names = (try? fm.contentsOfDirectory(atPath: dayFolder.path)) ?? []
            return names.filter { $0.contains("-") && !$0.hasPrefix(".") }.sorted().map { dayFolder.appendingPathComponent($0, isDirectory: true) }
        }
    }

    private static func looksLikeDay(_ name: String) -> Bool {
        name.count == 10 && name.split(separator: "-").map(\.count) == [4, 2, 2] && name.allSatisfy { $0.isNumber || $0 == "-" }
    }

    // MARK: - Reading and writing

    public func read(_ folder: URL) -> Note? {
        guard let text = try? String(contentsOf: folder.appendingPathComponent(NoteFile.name), encoding: .utf8) else { return nil }
        return NoteFile.parse(text)
    }

    public func write(_ note: Note) throws {
        let folder = folder(for: note)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try NoteFile.render(note).write(to: folder.appendingPathComponent(NoteFile.name), atomically: true, encoding: .utf8)
    }

    /// Put a file (a picture, the page's text) beside the note.
    public func attach(_ data: Data, named name: String, to note: Note) throws {
        let folder = folder(for: note)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try data.write(to: folder.appendingPathComponent(name), options: .atomic)
    }

    public func imageURLs(of note: Note) -> [URL] {
        let folder = folder(for: note)
        return note.images.map { folder.appendingPathComponent($0) }.filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    public func pageText(of note: Note) -> String? { text(NoteFile.pageText, of: note) }
    public func screenText(of note: Note) -> String? { text(NoteFile.screenText, of: note) }
    public func pictureText(of note: Note) -> String? { text(NoteFile.pictureText, of: note) }
    public func pageHTML(of note: Note) -> String? { text(NoteFile.pageHTML, of: note) }

    private func text(_ name: String, of note: Note) -> String? {
        guard let text = try? String(contentsOf: folder(for: note).appendingPathComponent(name), encoding: .utf8), !text.isEmpty else { return nil }
        return text
    }

    /// To the Trash, so a mistake can be undone. Returns where it went.
    @discardableResult
    public func trash(_ note: Note) throws -> URL? {
        var trashed: NSURL?
        let folder = folder(for: note)
        try FileManager.default.trashItem(at: folder, resultingItemURL: &trashed)
        // Leave no empty day behind.
        let day = folder.deletingLastPathComponent()
        if let rest = try? FileManager.default.contentsOfDirectory(atPath: day.path), rest.allSatisfy({ $0 == ".DS_Store" }) {
            try? FileManager.default.removeItem(at: day)
        }
        return trashed as URL?
    }

    /// Bring a trashed note back where it was.
    public func restore(_ note: Note, from trashed: URL) throws {
        let target = folder(for: note)
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: trashed, to: target)
    }
}
