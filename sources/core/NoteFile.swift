import Foundation

/// The on-disk form of a note: a front matter block, the Markdown as typed, and (below a marker)
/// a generated part that makes the file pleasant to open on its own.
///
///     ---
///     id: k7h2mx9p
///     created: 2026-11-25T14:32:05.120Z
///     kind: web
///     site: "arXiv"
///     url: "https://arxiv.org/abs/1706.03762"
///     ---
///
///     the note…
///
///     <!-- tiro: everything below is generated -->
///
///     > what was selected
///
///     ![](screenshot.jpg)
///
/// Values are JSON (also valid YAML), so titles with colons, quotes or newlines round-trip.
public enum NoteFile {
    public static let name = "note.md"
    /// The text of the page the note was taken on.
    public static let pageText = "page.txt"
    /// The words read off the pictures of whole pages.
    public static let screenText = "screen.txt"
    /// The words read off the pictures picked out (clips, images on a page, screenshots taken while talking).
    public static let pictureText = "pictures.txt"
    /// The article on the page, cleaned up for reading (HTML).
    public static let pageHTML = "page.html"

    static let marker = "<!-- tiro: everything below is generated -->"

    public static func render(_ note: Note) -> String {
        let s = note.source
        var lines = ["---", "id: \(note.id)", "created: \(stamp(note.createdAt))", "updated: \(stamp(note.updatedAt))", "kind: \(s.kind.rawValue)"]
        func field(_ key: String, _ value: String?) {
            guard let value, !value.isEmpty else { return }
            lines.append("\(key): \(json(value))")
        }
        field("app", s.app)
        field("bundle", s.bundle)
        field("window", s.window)
        field("title", s.title)
        field("site", s.site)
        field("subject", s.subject)
        field("author", s.author)
        field("published", s.published)
        field("summary", s.summary)
        field("url", s.url)
        field("open", s.reopen)
        if let facts = s.facts, !facts.isEmpty { lines.append("facts: \(json(facts))") }
        field("quote", note.quote)
        if !note.extraTags.isEmpty { lines.append("tags: \(json(note.extraTags))") }
        if !note.images.isEmpty { lines.append("images: \(json(note.images))") }
        if !note.pieces.isEmpty { lines.append("pieces: \(json(note.pieces))") }
        lines.append("---")

        var out = lines.joined(separator: "\n") + "\n\n" + note.text
        // In the order it happened: each page once, then what was highlighted, pictured and said there.
        var extras: [String] = []
        for section in Timeline.of(note) {
            let source = section.source
            if let url = source.url {
                extras.append("[\(escape(source.reading ?? url))](<\(url)>)")
            } else if let reading = source.reading {
                extras.append("*\(escape(source.place)) · \(escape(reading))*")
            }
            for shot in section.pageShots { extras.append("![](\(shot))") }
            for entry in section.entries {
                switch entry {
                case .quote(let quote): extras.append(quote.components(separatedBy: "\n").map { "> \($0)" }.joined(separator: "\n"))
                case .image(let image): extras.append("![](\(image))")
                case .said(let words): extras.append(words)
                }
            }
        }
        if !extras.isEmpty {
            out += "\n\n" + marker + "\n\n" + extras.joined(separator: "\n\n") + "\n"
        }
        return out
    }

    /// nil when the text isn't a Tiro note (no front matter, or no id in it).
    public static func parse(_ text: String) -> Note? {
        let text = text.replacingOccurrences(of: "\r\n", with: "\n")
        guard text.hasPrefix("---\n") else { return nil }
        let lines = text.components(separatedBy: "\n")
        guard let end = lines.dropFirst().firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == "---" }) else { return nil }
        var fields: [String: String] = [:]
        for line in lines[1..<end] {
            guard let colon = line.firstIndex(of: ":") else { continue }
            fields[line[..<colon].trimmingCharacters(in: .whitespaces)] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        guard let id = fields["id"].map(string), !id.isEmpty else { return nil }
        func field(_ key: String) -> String? { fields[key].map(string).flatMap { $0.isEmpty ? nil : $0 } }

        var body = lines[(end + 1)...].joined(separator: "\n")
        if let cut = body.range(of: marker) {
            body = String(body[..<cut.lowerBound])
            // render() puts one blank line between the note and the generated part.
            if body.hasSuffix("\n\n") { body.removeLast(2) }
        }
        if body.hasPrefix("\n") { body.removeFirst() }

        let created = field("created").flatMap(date) ?? Date(timeIntervalSince1970: 0)
        return Note(
            id: id,
            text: body,
            createdAt: created,
            updatedAt: field("updated").flatMap(date) ?? created,
            source: NoteSource(
                kind: field("kind").flatMap(NoteSource.Kind.init(rawValue:)) ?? .manual,
                app: field("app"), bundle: field("bundle"), window: field("window"), url: field("url"),
                title: field("title"), site: field("site"), subject: field("subject"), author: field("author"),
                published: field("published"), summary: field("summary"),
                facts: fields["facts"].flatMap { try? JSONDecoder().decode([Fact].self, from: Data($0.utf8)) }, reopen: field("open")
            ),
            quote: field("quote"),
            extraTags: fields["tags"].map(strings) ?? [],
            images: fields["images"].map(strings) ?? [],
            pieces: fields["pieces"].flatMap(pieces) ?? []
        )
    }

    // MARK: - Values

    private static func stamp(_ date: Date) -> String {
        date.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true))
    }

    private static func date(_ text: String) -> Date? {
        (try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
            ?? (try? Date(text, strategy: Date.ISO8601FormatStyle()))
    }

    private static func pieces(_ raw: String) -> [NotePiece]? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode([NotePiece].self, from: Data(raw.utf8))
    }

    private static func json<T: Encodable>(_ value: T) -> String {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = .withoutEscapingSlashes
        return (try? encoder.encode(value)).flatMap { String(data: $0, encoding: .utf8) } ?? "\"\""
    }

    /// A JSON string, or the bare word if someone edited the file by hand.
    private static func string(_ raw: String) -> String {
        guard raw.hasPrefix("\""), let data = raw.data(using: .utf8),
              let value = try? JSONDecoder().decode(String.self, from: data) else { return raw }
        return value
    }

    /// A JSON list, or YAML's bare `[a, b]`.
    private static func strings(_ raw: String) -> [String] {
        if let data = raw.data(using: .utf8), let value = try? JSONDecoder().decode([String].self, from: data) { return value }
        return raw.trimmingCharacters(in: CharacterSet(charactersIn: "[] "))
            .split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    private static func escape(_ title: String) -> String {
        title.replacingOccurrences(of: "[", with: "\\[").replacingOccurrences(of: "]", with: "\\]").replacingOccurrences(of: "\n", with: " ")
    }
}
