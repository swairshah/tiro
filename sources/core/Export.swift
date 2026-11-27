import Foundation

/// Notes in the shapes other programs (and agents) read.
public enum Export {
    /// A note as JSON sees it: flat where that's easier, with absolute paths to its files.
    public struct Record: Encodable {
        struct Match: Encodable { let field: String; let snippet: String }
        /// Added to the note after it was started.
        struct Piece: Encodable {
            let at: String; let place: String; let title: String?; let url: String?; let link: String?; let quote: String?; let images: [String]; let facts: [String: String]?
            /// Words said aloud at this point.
            let said: String?
        }

        let id: String
        let createdAt: String
        let updatedAt: String
        let day: String
        let text: String
        let quote: String?
        let tags: [String]
        let kind: String
        let place: String
        let site: String?
        let host: String?
        let subject: String?
        let title: String?
        let url: String?
        /// Opens the page scrolled to what was selected.
        let link: String?
        let app: String?
        let bundle: String?
        let window: String?
        let author: String?
        let published: String?
        let summary: String?
        /// What the app said: directory, branch, vault, line…
        let facts: [String: String]?
        /// Goes back to it ("obsidian://…").
        let reopen: String?
        let images: [String]
        let folder: String
        let pieces: [Piece]
        let match: Match?
        let pageText: String?
        let screenText: String?
    }

    public static func record(_ note: Note, in library: Library, hit: Hit? = nil, full: Bool = false) -> Record {
        let s = note.source, folder = library.folder(for: note)
        let pieces = note.pieces.map { piece in
            Record.Piece(at: iso(piece.at), place: piece.source.place, title: piece.source.reading, url: piece.source.url,
                         link: piece.source.url.map { Page.link($0, to: piece.quote) }, quote: piece.quote,
                         images: piece.images.map { folder.appendingPathComponent($0).path }, facts: dictionary(piece.source.facts), said: piece.said)
        }
        return Record(
            id: note.id, createdAt: iso(note.createdAt), updatedAt: iso(note.updatedAt), day: When.dayName(note.createdAt),
            text: note.text, quote: note.quote, tags: note.tags, kind: s.kind.rawValue, place: s.place, site: s.site, host: s.host,
            subject: s.subject, title: s.reading, url: s.url, link: s.url.map { Page.link($0, to: note.quote) }, app: s.app,
            bundle: s.bundle, window: s.window, author: s.author, published: s.published, summary: s.summary,
            facts: dictionary(s.facts), reopen: s.reopen,
            images: library.imageURLs(of: note).map(\.path), folder: folder.path, pieces: pieces,
            match: hit.flatMap { h in h.field.flatMap { f in h.snippet.map { Record.Match(field: f.rawValue, snippet: $0.plain) } } },
            pageText: full ? library.pageText(of: note) : nil, screenText: full ? library.screenText(of: note) : nil
        )
    }

    private static func dictionary(_ facts: [Fact]?) -> [String: String]? {
        facts.map { Dictionary($0.map { ($0.key, $0.value) }, uniquingKeysWith: { a, _ in a }) }
    }

    /// Local time with its offset: readable, and unambiguous.
    private static func iso(_ date: Date) -> String {
        date.formatted(Date.ISO8601FormatStyle(timeZone: .current))
    }

    public static func json<T: Encodable>(_ value: T) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return (try? encoder.encode(value)).map { String(decoding: $0, as: UTF8.self) } ?? "null"
    }

    /// One note as Markdown: what was written, what it's about, and where.
    public static func markdown(_ note: Note, in library: Library, heading: String = "##", page: Bool = false) -> String {
        let s = note.source
        var out = ["\(heading) \(time(note.createdAt)) · \(s.place) (\(note.id))"]
        if !note.isBlank { out.append(note.text.trimmingCharacters(in: .newlines)) }
        let sections = Timeline.of(note), folder = library.folder(for: note)
        func entries(_ section: Timeline.Section) -> [String] {
            section.entries.map { entry in
                switch entry {
                case .quote(let quote): return quote.components(separatedBy: "\n").map { "> \($0)" }.joined(separator: "\n")
                case .image(let name): return "- Image: \(folder.appendingPathComponent(name).path)"
                case .said(let words): return "Said: \(words)"
                }
            }
        }
        if let first = sections.first { out += entries(first) }
        var facts: [String] = []
        if let url = s.url {
            facts.append("- Page: [\((s.reading ?? url).replacingOccurrences(of: "\n", with: " "))](<\(Page.link(url, to: note.quote))>)")
        } else if let reading = s.reading {
            facts.append("- Window: \(reading)")
        }
        for fact in s.facts ?? [] { facts.append("- \(fact.label): \(fact.value)") }
        if let reopen = s.reopen { facts.append("- Open: <\(reopen)>") }
        if let subject = s.subject { facts.append("- About: \(subject)") }
        if let author = s.author { facts.append("- Author: \(author)") }
        if let published = s.published { facts.append("- Published: \(published)") }
        if s.kind == .web, let app = s.app { facts.append("- App: \(app)") }
        if !note.tags.isEmpty { facts.append("- Tags: " + note.tags.map { "#\($0)" }.joined(separator: " ")) }
        for shot in sections.first?.pageShots ?? [] { facts.append("- Screenshot: \(folder.appendingPathComponent(shot).path)") }
        if !facts.isEmpty { out.append(facts.joined(separator: "\n")) }
        for section in sections.dropFirst() {
            let source = section.source
            var lines = ["Then \(time(section.at)) · \(source.place)"]
            var facts: [String] = []
            let quote = section.entries.lazy.compactMap { if case .quote(let q) = $0 { q } else { nil } }.first
            if let url = source.url { facts.append("- Page: [\((source.reading ?? url).replacingOccurrences(of: "\n", with: " "))](<\(Page.link(url, to: quote))>)") }
            else if let reading = source.reading { facts.append("- Window: \(reading)") }
            for fact in source.facts ?? [] { facts.append("- \(fact.label): \(fact.value)") }
            for shot in section.pageShots { facts.append("- Screenshot: \(folder.appendingPathComponent(shot).path)") }
            if !facts.isEmpty { lines.append(facts.joined(separator: "\n")) }
            out.append((lines + entries(section)).joined(separator: "\n\n"))
        }
        if page, let text = library.pageText(of: note) ?? library.screenText(of: note) {
            out.append("\(heading)# Page text\n\n\(text)")
        }
        return out.joined(separator: "\n\n")
    }

    private static func time(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }
}
