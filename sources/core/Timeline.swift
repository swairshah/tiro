import Foundation

/// A note read in the order it happened: a section for each stretch on one page, with the
/// page's picture for context, then what was highlighted, pictured and said there.
public enum Timeline {
    public enum Entry: Equatable, Sendable {
        case quote(String)
        case image(String)
        case said(String)
    }

    public struct Section: Equatable, Sendable {
        public var source: NoteSource
        public var at: Date
        /// The whole window, as it looked: context, not content.
        public var pageShots: [String] = []
        public var entries: [Entry] = []
    }

    /// The picture of the page that's taken on its own, as opposed to one picked out of it.
    public static func isPageShot(_ name: String) -> Bool { name.hasPrefix("screenshot") }

    public static func of(_ note: Note) -> [Section] {
        let later = Set(note.pieces.flatMap(\.images))
        let first = NotePiece(at: note.createdAt, source: note.source, quote: note.quote, images: note.images.filter { !later.contains($0) })
        var sections: [Section] = []
        for piece in [first] + note.pieces {
            if sections.isEmpty || !samePlace(sections[sections.count - 1].source, piece.source) {
                sections.append(Section(source: piece.source, at: piece.at))
            }
            var section = sections.removeLast()
            if let quote = piece.quote, !quote.isEmpty { section.entries.append(.quote(quote)) }
            for image in piece.images {
                if isPageShot(image) { section.pageShots.append(image) } else { section.entries.append(.image(image)) }
            }
            if let said = piece.said, !said.isEmpty { section.entries.append(.said(said)) }
            sections.append(section)
        }
        return sections
    }

    /// Same page (whatever's after the `#`), or the same window of an app.
    public static func samePlace(_ a: NoteSource, _ b: NoteSource) -> Bool {
        if let x = a.url, let y = b.url { return Page.key(x) == Page.key(y) }
        return a.url == nil && b.url == nil && a.placeKey == b.placeKey && a.window == b.window
    }
}

/// What Hearsay hands back for a dictation: words, with `[Figure N]` where a screenshot was taken
/// and a `Figure N: /path` line for each at the end. Its tidying-up pass can respell those
/// ("[Figure: 2]", "[Figure 2]: /path"), so any of them will do, and a picture whose marker got lost
/// still comes, at the end.
public enum Spoken {
    public enum Part: Equatable, Sendable {
        case words(String)
        case figure(String)
    }

    public static func parts(_ text: String) -> [Part] {
        var paths: [Int: String] = [:]
        var lines: [String] = []
        for line in text.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            let match = trimmed.wholeMatch(of: #/\[?\s*Figure\s*:?\s*(\d+)\s*\]?\s*:\s*(.+)/#.ignoresCase()).map { ($0.1, $0.2) }
                ?? trimmed.wholeMatch(of: #/\[\s*Figure\s*:?\s*(\d+)\s*\]\s*\((.+)\)/#.ignoresCase()).map { ($0.1, $0.2) }
            if let match, let n = Int(match.0), let path = path(String(match.1)) {
                paths[n] = path
            } else {
                lines.append(line)
            }
        }
        var parts: [Part] = [], placed = Set<Int>()
        func words(_ s: Substring) {
            let w = s.trimmingCharacters(in: .whitespacesAndNewlines)
            if !w.isEmpty { parts.append(.words(w)) }
        }
        let body = lines.joined(separator: "\n")
        var rest = body[...]
        while let marker = rest.firstMatch(of: #/\[\s*Figure\s*:?\s*(\d+)\s*\]/#.ignoresCase()) {
            words(rest[..<marker.range.lowerBound])
            if let n = Int(marker.1), let path = paths[n], placed.insert(n).inserted { parts.append(.figure(path)) }
            rest = rest[marker.range.upperBound...]
        }
        words(rest)
        for n in paths.keys.sorted() where !placed.contains(n) { parts.append(.figure(paths[n]!)) }
        return parts
    }

    /// A file's path, however it was written: plain, in backticks or angle brackets, as a link or a file URL.
    private static func path(_ raw: String) -> String? {
        var p = raw.trimmingCharacters(in: .whitespaces)
        if let link = p.firstMatch(of: #/\]\(([^)]+)\)/#) { p = String(link.1) }
        p = p.trimmingCharacters(in: CharacterSet(charactersIn: "`<>\"' "))
        if p.hasPrefix("file://") { p = URL(string: p)?.path ?? p }
        if p.hasPrefix("~/") { p = NSString(string: p).expandingTildeInPath }
        return p.hasPrefix("/") ? p : nil
    }
}
