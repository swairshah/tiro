import Foundation
import SQLite3

/// A note found by a search, and the bit of it that matched.
public struct Hit: Sendable, Equatable {
    public enum Field: String, Sendable, Codable { case note, quote, title, place, page, screen, picture }

    public var note: Note
    /// Where the words were found; nil when only filters were given.
    public var field: Field?
    public var snippet: Snippet?
}

/// A line of text with the matched words picked out.
public struct Snippet: Sendable, Equatable {
    public struct Run: Sendable, Equatable {
        public var text: String
        public var matched: Bool
    }

    public var runs: [Run]
    public var plain: String { runs.map(\.text).joined() }

    static let open: Character = "\u{2}", close: Character = "\u{3}"

    init(marked: String) {
        runs = []
        var current = "", inside = false
        func flush(_ matched: Bool) {
            if !current.isEmpty { runs.append(Run(text: current, matched: matched)) }
            current = ""
        }
        for c in marked {
            if c == Self.open { flush(inside); inside = true }
            else if c == Self.close { flush(inside); inside = false }
            else { current.append(c.isNewline ? " " : c) }
        }
        flush(inside)
    }
}

/// A site or app that notes were taken on.
public struct Place: Identifiable, Sendable, Equatable {
    public var id: String { key }
    public var key: String
    public var name: String
    public var kind: NoteSource.Kind
    public var host: String?
    public var bundle: String?
    public var count: Int
    public var latest: Date
}

/// SQLite full-text index over the library. A cache: it follows the files (edited by the app, the
/// CLI, Obsidian or anything else) whenever `sync` is called, and can be deleted at any time.
/// Use one instance from one thread at a time; the app and the CLI can each have their own.
public final class Index {
    private let library: Library
    private var db: OpaquePointer?
    private static let version = 7
    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    public struct Failure: Error, LocalizedError {
        public let message: String
        public var errorDescription: String? { message }
    }

    /// `inMemory` leaves nothing behind (tests, or a library folder that can't be written).
    public init(library: Library, inMemory: Bool = false) throws {
        self.library = library
        if inMemory {
            try open(":memory:")
        } else {
            try? FileManager.default.createDirectory(at: library.indexURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            do {
                try open(library.indexURL.path)
            } catch {
                // A damaged index is only a cache: throw it away and start over.
                close()
                for suffix in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: library.indexURL.path + suffix) }
                do { try open(library.indexURL.path) } catch { close(); try open(":memory:") }
            }
        }
    }

    deinit { close() }

    private func close() {
        sqlite3_close_v2(db)
        db = nil
    }

    private func open(_ path: String) throws {
        guard sqlite3_open_v2(path, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK else { throw failure() }
        sqlite3_busy_timeout(db, 3000)
        try run("PRAGMA journal_mode = WAL")
        try run("PRAGMA synchronous = NORMAL")
        if try scalar("PRAGMA user_version") != Self.version {
            try run("DROP TABLE IF EXISTS notes")
            try run("DROP TABLE IF EXISTS words")
            try run("DROP TABLE IF EXISTS sources")
            try run("PRAGMA user_version = \(Self.version)")
        }
        try run("""
            CREATE TABLE IF NOT EXISTS notes (
                id TEXT PRIMARY KEY, path TEXT NOT NULL, stamp TEXT NOT NULL, json TEXT NOT NULL, created REAL NOT NULL, tags TEXT NOT NULL,
                blank INTEGER NOT NULL, quoted INTEGER NOT NULL, images INTEGER NOT NULL, haspage INTEGER NOT NULL)
            """)
        try run("CREATE INDEX IF NOT EXISTS notes_created ON notes (created)")
        // Everywhere a note was taken: usually one place, but a note can gather from several.
        try run("""
            CREATE TABLE IF NOT EXISTS sources (
                note TEXT NOT NULL, place TEXT NOT NULL, name TEXT NOT NULL, kind TEXT NOT NULL, host TEXT, app TEXT, bundle TEXT, page TEXT)
            """)
        try run("CREATE INDEX IF NOT EXISTS sources_note ON sources (note)")
        try run("CREATE INDEX IF NOT EXISTS sources_page ON sources (page)")
        try run("""
            CREATE VIRTUAL TABLE IF NOT EXISTS words USING fts5(
                id UNINDEXED, note, quote, title, place, page, screen, pictures,
                tokenize = 'porter unicode61 remove_diacritics 2', prefix = '2 3')
            """)
    }

    // MARK: - Following the files

    /// Bring the index up to date. Returns whether anything had changed.
    @discardableResult
    public func sync() throws -> Bool {
        var known: [String: (id: String, stamp: String)] = [:]
        try query("SELECT path, id, stamp FROM notes") { known[$0.text(0)] = ($0.text(1), $0.text(2)) }

        var changed: [(URL, String, String)] = []
        var seen = Set<String>()
        for folder in library.noteFolders() {
            let path = folder.deletingLastPathComponent().lastPathComponent + "/" + folder.lastPathComponent
            guard let stamp = Self.stamp(folder) else { continue }
            seen.insert(path)
            if known[path]?.stamp != stamp { changed.append((folder, path, stamp)) }
        }
        let gone = known.filter { !seen.contains($0.key) }
        guard !changed.isEmpty || !gone.isEmpty else { return false }

        try run("BEGIN IMMEDIATE")
        do {
            for (_, entry) in gone { try remove(entry.id) }
            for (folder, path, stamp) in changed {
                guard let note = library.read(folder) else {
                    if let entry = known[path] { try remove(entry.id) }
                    continue
                }
                try insert(note, folder: folder, path: path, stamp: stamp)
            }
            try run("COMMIT")
        } catch {
            try? run("ROLLBACK")
            throw error
        }
        return true
    }

    /// Changes whenever any file that's indexed does; nil when there's no note in the folder.
    private static func stamp(_ folder: URL) -> String? {
        func part(_ name: String) -> String {
            var info = stat()
            guard stat(folder.appendingPathComponent(name).path, &info) == 0 else { return "-" }
            return "\(info.st_mtimespec.tv_sec).\(info.st_mtimespec.tv_nsec).\(info.st_size)"
        }
        let note = part(NoteFile.name)
        return note == "-" ? nil : [note, part(NoteFile.pageText), part(NoteFile.screenText), part(NoteFile.pictureText)].joined(separator: "|")
    }

    private func remove(_ id: String) throws {
        try run("DELETE FROM notes WHERE id = ?", [id])
        try run("DELETE FROM words WHERE id = ?", [id])
        try run("DELETE FROM sources WHERE note = ?", [id])
    }

    private func insert(_ note: Note, folder: URL, path: String, stamp: String) throws {
        func text(_ name: String) -> String { (try? String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8)) ?? "" }
        let page = text(NoteFile.pageText), screen = text(NoteFile.screenText), pictures = text(NoteFile.pictureText)
        try remove(note.id)
        let json = String(decoding: try JSONEncoder().encode(note), as: UTF8.self)
        try run("INSERT OR REPLACE INTO notes VALUES (?,?,?,?,?,?,?,?,?,?)", [
            note.id, path, stamp, json, note.createdAt.timeIntervalSince1970, " " + note.tags.joined(separator: " ") + " ",
            note.isBlank && note.said.isEmpty ? 1 : 0, note.quotes.isEmpty ? 0 : 1, note.images.count, page.isEmpty ? 0 : 1,
        ])
        var titles: [String] = [], places: [String] = []
        for s in note.sources {
            try run("INSERT INTO sources VALUES (?,?,?,?,?,?,?,?)", [
                note.id, s.placeKey, s.place, s.kind.rawValue, s.host, s.app, s.bundle, s.url.map(Page.key),
            ])
            for title in [s.title, s.window == s.title ? nil : s.window, s.subject, s.author, s.summary].compactMap({ $0 }) + (s.facts ?? []).map(\.value) where !titles.contains(title) { titles.append(title) }
            for place in [s.site, s.host, s.app, s.url].compactMap({ $0 }) where !places.contains(place) { places.append(place) }
        }
        let title = titles.joined(separator: " · "), place = (places + note.extraTags).joined(separator: " ")
        try run("INSERT INTO words (id, note, quote, title, place, page, screen, pictures) VALUES (?,?,?,?,?,?,?,?)", [
            note.id, note.words, note.quotes.joined(separator: "\n"), title, place, page, screen, pictures,
        ])
    }

    // MARK: - Asking

    public func note(id: String) throws -> Note? {
        try notes("SELECT json FROM notes WHERE id = ?", [id]).first
    }

    /// Notes whose id starts with `prefix`, newest first.
    public func notes(idPrefix prefix: String) throws -> [Note] {
        try notes("SELECT json FROM notes WHERE substr(id, 1, ?) = ? ORDER BY created DESC", [prefix.count, prefix.lowercased()])
    }

    public func count() throws -> Int { try scalar("SELECT count(*) FROM notes") }

    /// Notes that fit the filters, best match first when there are words to find, else newest first.
    public func search(_ query: Query, limit: Int = 200) throws -> [Hit] {
        var (conditions, values) = filters(query)
        guard let match = query.match else {
            // Words with nothing to index in them ("--", "→") can only be looked for as they are.
            for term in query.terms { conditions.append("json LIKE ? ESCAPE '\\'"); values.append("%" + Self.escapeLike(term) + "%") }
            let sql = "SELECT json FROM notes" + (conditions.isEmpty ? "" : " WHERE " + conditions.joined(separator: " AND ")) + " ORDER BY created DESC LIMIT ?"
            return try notes(sql, values + [limit]).map { Hit(note: $0) }
        }
        let fields: [(Int, Hit.Field)] = [(1, .note), (2, .quote), (7, .picture), (3, .title), (4, .place), (5, .page), (6, .screen)]
        let snippets = fields.map { "snippet(words, \($0.0), char(2), char(3), '…', 22)" }.joined(separator: ", ")
        // A page can repeat a word fifty times; what you wrote about it once still comes first.
        let sql = """
            SELECT notes.json, \(snippets) FROM words JOIN notes ON notes.id = words.id
            WHERE words MATCH ?\(conditions.map { " AND " + $0 }.joined())
            ORDER BY bm25(words, 0, 10, 8, 6, 4, 0.05, 0.04, 7), notes.created DESC LIMIT ?
            """
        var hits: [Hit] = []
        try self.query(sql, [match] + values + [limit]) { row in
            guard let note = Self.decode(row.text(0)) else { return }
            var hit = Hit(note: note)
            // The snippets follow the note in the row, in the order of `fields`.
            for (i, (_, field)) in fields.enumerated() {
                let marked = row.text(i + 1)
                guard marked.contains(Snippet.open) else { continue }
                hit.field = field
                hit.snippet = Snippet(marked: marked)
                break
            }
            hits.append(hit)
        }
        if hits.isEmpty { return try inside(query, conditions, values, limit) }
        return hits
    }

    /// Nothing starts with those words; look for them in the middle of others ("cursor" in "faircursor").
    private func inside(_ query: Query, _ conditions: [String], _ values: [Any?], _ limit: Int) throws -> [Hit] {
        var conditions = conditions, values = values
        for term in query.terms {
            conditions.append("json LIKE ? ESCAPE '\\'")
            values.append("%" + Self.escapeLike(term) + "%")
        }
        for term in query.excluded {
            conditions.append("json NOT LIKE ? ESCAPE '\\'")
            values.append("%" + Self.escapeLike(term) + "%")
        }
        return try notes("SELECT json FROM notes WHERE " + conditions.joined(separator: " AND ") + " ORDER BY created DESC LIMIT ?", values + [limit]).map { Hit(note: $0) }
    }

    private func filters(_ query: Query) -> ([String], [Any?]) {
        var conditions: [String] = [], values: [Any?] = []
        func add(_ sql: String, _ more: Any?...) {
            conditions.append(sql)
            values += more
        }
        if let from = query.from { add("notes.created >= ?", from.timeIntervalSince1970) }
        if let until = query.until { add("notes.created < ?", until.timeIntervalSince1970) }
        for place in query.places {
            // "arxiv.org" also means its subdomains; a place key ("web:arxiv.org") means exactly that.
            if place.contains(":") || place == "desktop" || place == "manual" {
                add("notes.id IN (SELECT note FROM sources WHERE place = ?)", place)
            } else {
                let like = "%" + Self.escapeLike(place) + "%"
                add("notes.id IN (SELECT note FROM sources WHERE name LIKE ? ESCAPE '\\' OR host LIKE ? ESCAPE '\\' OR app LIKE ? ESCAPE '\\' OR bundle LIKE ? ESCAPE '\\')", like, like, like, like)
            }
        }
        for tag in query.tags { add("notes.tags LIKE ? ESCAPE '\\'", "% " + Self.escapeLike(tag) + " %") }
        if let url = query.pageURL { add("notes.id IN (SELECT note FROM sources WHERE page = ?)", Page.key(url)) }
        for has in query.has {
            switch has {
            case .text: add("notes.blank = 0")
            case .quote: add("notes.quoted = 1")
            case .image: add("notes.images > 0")
            case .page: add("notes.haspage = 1")
            }
        }
        return (conditions, values)
    }

    /// Notes per day ("2026-11-25"), in the user's time zone.
    public func days(_ query: Query = Query(), calendar: Calendar = .current) throws -> [String: Int] {
        let (conditions, values) = filters(query)
        var counts: [String: Int] = [:]
        try self.query("SELECT created FROM notes" + (conditions.isEmpty ? "" : " WHERE " + conditions.joined(separator: " AND ")), values) { row in
            counts[When.dayName(Date(timeIntervalSince1970: row.real(0)), calendar: calendar), default: 0] += 1
        }
        return counts
    }

    /// Where notes were taken, the most used first.
    public func places(_ query: Query = Query()) throws -> [Place] {
        let (conditions, values) = filters(query)
        var out: [Place] = []
        // The bare columns come from the row with the latest date (SQLite's rule for max()).
        let sql = "SELECT sources.place, sources.name, sources.host, sources.bundle, count(DISTINCT notes.id), max(notes.created), sources.kind FROM sources JOIN notes ON notes.id = sources.note"
            + (conditions.isEmpty ? "" : " WHERE " + conditions.joined(separator: " AND "))
            + " GROUP BY sources.place ORDER BY count(DISTINCT notes.id) DESC, max(notes.created) DESC"
        try self.query(sql, values) { row in
            out.append(Place(key: row.text(0), name: row.text(1), kind: NoteSource.Kind(rawValue: row.text(6)) ?? .app, host: row.optional(2), bundle: row.optional(3),
                             count: row.int(4), latest: Date(timeIntervalSince1970: row.real(5))))
        }
        return out
    }

    /// Every tag and how many notes wear it, the most used first.
    public func tags(_ query: Query = Query()) throws -> [(tag: String, count: Int)] {
        let (conditions, values) = filters(query)
        var counts: [String: Int] = [:]
        try self.query("SELECT tags FROM notes" + (conditions.isEmpty ? "" : " WHERE " + conditions.joined(separator: " AND ")), values) { row in
            for tag in row.text(0).split(separator: " ") { counts[String(tag), default: 0] += 1 }
        }
        return counts.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.map { ($0.key, $0.value) }
    }

    private static func escapeLike(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "%", with: "\\%").replacingOccurrences(of: "_", with: "\\_")
    }

    private static func decode(_ json: String) -> Note? {
        try? JSONDecoder().decode(Note.self, from: Data(json.utf8))
    }

    private func notes(_ sql: String, _ values: [Any?]) throws -> [Note] {
        var out: [Note] = []
        try query(sql, values) { row in
            if let note = Self.decode(row.text(0)) { out.append(note) }
        }
        return out
    }

    // MARK: - SQLite

    private struct Row {
        let statement: OpaquePointer?
        func text(_ i: Int) -> String { optional(i) ?? "" }
        func optional(_ i: Int) -> String? { sqlite3_column_text(statement, Int32(i)).map { String(cString: $0) } }
        func int(_ i: Int) -> Int { Int(sqlite3_column_int64(statement, Int32(i))) }
        func real(_ i: Int) -> Double { sqlite3_column_double(statement, Int32(i)) }
    }

    private func failure() -> Failure {
        Failure(message: db.map { String(cString: sqlite3_errmsg($0)) } ?? "can't open the search index")
    }

    private func run(_ sql: String, _ values: [Any?] = []) throws { try query(sql, values) { _ in } }

    private func scalar(_ sql: String) throws -> Int {
        var value = 0
        try query(sql) { value = $0.int(0) }
        return value
    }

    private func query(_ sql: String, _ values: [Any?] = [], _ each: (Row) -> Void) throws {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { throw failure() }
        defer { sqlite3_finalize(statement) }
        for (i, value) in values.enumerated() {
            let n = Int32(i + 1)
            switch value {
            case let s as String: sqlite3_bind_text(statement, n, s, -1, Self.transient)
            case let v as Int: sqlite3_bind_int64(statement, n, Int64(v))
            case let v as Double: sqlite3_bind_double(statement, n, v)
            default: sqlite3_bind_null(statement, n)
            }
        }
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW: each(Row(statement: statement))
            case SQLITE_DONE: return
            default: throw failure()
            }
        }
    }
}
