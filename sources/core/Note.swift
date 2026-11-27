import Foundation

/// Where a note was taken: a web page, an app window, the Desktop, or nowhere on screen (the CLI).
public struct NoteSource: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable { case web, app, desktop, manual }

    public var kind: Kind
    /// The app in front: "Google Chrome", "com.google.Chrome".
    public var app: String?
    public var bundle: String?
    /// The window's title as the app gave it.
    public var window: String?
    /// The page, or the file open in the window (a file URL) when the app says.
    public var url: String?
    /// The page or document's own title, without what the browser adds to it.
    public var title: String?
    /// Who publishes the page ("arXiv", "GitHub", "nytimes.com").
    public var site: String?
    /// What on that site: "owner/repo", "arXiv:1706.03762", "r/macapps".
    public var subject: String?
    public var author: String?
    /// When the page says it was published, as it says it.
    public var published: String?
    /// The page's own description.
    public var summary: String?
    /// What the app said about itself, by whoever can read that app ("Directory", "Vault").
    public var facts: [Fact]?
    /// Goes back to it, when opening `url` in the app wouldn't.
    public var reopen: String?

    public init(kind: Kind, app: String? = nil, bundle: String? = nil, window: String? = nil, url: String? = nil,
                title: String? = nil, site: String? = nil, subject: String? = nil, author: String? = nil,
                published: String? = nil, summary: String? = nil, facts: [Fact]? = nil, reopen: String? = nil) {
        self.kind = kind
        self.app = app
        self.bundle = bundle
        self.window = window
        self.url = url
        self.title = title
        self.site = site
        self.subject = subject
        self.author = author
        self.published = published
        self.summary = summary
        self.facts = facts
        self.reopen = reopen
    }

    public static let desktop = NoteSource(kind: .desktop)
    public static let manual = NoteSource(kind: .manual)

    /// The host without "www.", for web pages.
    public var host: String? {
        guard kind == .web, let url else { return nil }
        return Page.host(of: url)
    }

    /// Short name of the place: "arXiv", "Xcode", "Desktop".
    public var place: String {
        switch kind {
        // Notes from before Tiro called it Twitter again.
        case .web: return Page.isTwitter(host: host) ? "Twitter" : site ?? host ?? app ?? "Web"
        case .app: return app ?? "App"
        case .desktop: return "Desktop"
        case .manual: return "Written in Tiro"
        }
    }

    /// What was being read: the page or document's title, as best we know it.
    public var reading: String? {
        for candidate in [title, window] {
            guard var text = candidate?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty, text != place else { continue }
            if Page.isTwitter(host: host) { text = Page.twitter(text).replacingOccurrences(of: #" / X$"#, with: "", options: .regularExpression) }
            return text
        }
        return subject
    }

    /// Two notes share a place when this matches ("web:arxiv.org", "app:com.apple.dt.Xcode").
    public var placeKey: String {
        switch kind {
        case .web: return "web:\(host ?? "")"
        case .app: return "app:\(bundle ?? app ?? "")"
        case .desktop: return "desktop"
        case .manual: return "manual"
        }
    }
}

/// Something added to a note after it was started, from the same page or another.
public struct NotePiece: Codable, Equatable, Sendable {
    public var at: Date
    public var source: NoteSource
    /// What was selected.
    public var quote: String?
    /// Names of its pictures, which are also among the note's.
    public var images: [String]
    /// Words said aloud at this point, while looking at `source`.
    public var said: String?

    public init(at: Date = Date(), source: NoteSource, quote: String? = nil, images: [String] = [], said: String? = nil) {
        self.at = at
        self.source = source
        self.quote = quote
        self.images = images
        self.said = said
    }
}

public struct Note: Codable, Identifiable, Equatable, Sendable {
    /// Eight letters and digits; any unique prefix names the note on the command line.
    public let id: String
    /// What was typed, as Markdown. May be empty: the place alone can be worth keeping.
    public var text: String
    public let createdAt: Date
    public var updatedAt: Date
    public var source: NoteSource
    /// What was selected on the page when the note was taken.
    public var quote: String?
    /// Tags added by hand, on top of the `#tags` written in the text.
    public var extraTags: [String]
    /// Pictures in the note's folder, the page first, then any clips.
    public var images: [String]
    /// What was added later, in order. `source` and `quote` are what it was started with.
    public var pieces: [NotePiece]

    public init(id: String = Note.newID(), text: String = "", createdAt: Date = Date(), updatedAt: Date? = nil,
                source: NoteSource, quote: String? = nil, extraTags: [String] = [], images: [String] = [],
                pieces: [NotePiece] = []) {
        self.id = id
        self.text = text
        self.createdAt = createdAt
        self.updatedAt = updatedAt ?? createdAt
        self.source = source
        self.quote = quote
        self.extraTags = extraTags
        self.images = images
        self.pieces = pieces
    }

    /// Everything that was selected, in order.
    public var quotes: [String] { ([quote] + pieces.map(\.quote)).compactMap { $0 } }
    /// Everywhere it was taken, in order.
    public var sources: [NoteSource] { [source] + pieces.map(\.source) }
    /// Everything said aloud, in order.
    public var said: [String] { pieces.compactMap(\.said) }
    /// What was typed and what was said: everything in the note's own words.
    public var words: String { ([text.trimmingCharacters(in: .whitespacesAndNewlines)] + said).filter { !$0.isEmpty }.joined(separator: "\n\n") }

    /// No vowels and no look-alikes, so an id never spells anything or gets misread.
    private static let idAlphabet = Array("bcdfghjkmnpqrstvwxz23456789")

    public static func newID() -> String {
        String((0..<8).map { _ in idAlphabet.randomElement()! })
    }

    public var isBlank: Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// Every tag, lowercased, in order, once.
    public var tags: [String] {
        var seen = Set<String>()
        return (Tags.inText(text) + extraTags.map { $0.lowercased() }).filter { seen.insert($0).inserted }
    }

    /// First line of the note without its Markdown markers; what was quoted or read if nothing was typed.
    public var headline: String {
        let line = text.split(separator: "\n").lazy
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty }
        if let line {
            let plain = Markdown.plain(line)
            return plain.isEmpty ? line : plain
        }
        if let first = said.first { return first.split(separator: "\n").first.map(String.init) ?? first }
        if let quote, !quote.isEmpty { return "“\(quote.split(separator: "\n").first.map(String.init) ?? quote)”" }
        return source.reading ?? source.place
    }
}

public enum Tags {
    private static let pattern = try! NSRegularExpression(pattern: #"(?<![\w/#&])#([\p{L}][\p{L}\p{N}_-]*)"#)

    /// `#tags` in the text. A heading ("# Title") and a link's fragment ("/page#part") aren't tags.
    public static func inText(_ text: String) -> [String] {
        ranges(in: text).map { (text as NSString).substring(with: $0).dropFirst().lowercased() }
    }

    /// Where the tags are, including their `#`.
    public static func ranges(in text: String) -> [NSRange] {
        let whole = NSRange(location: 0, length: (text as NSString).length)
        return pattern.matches(in: text, range: whole).map(\.range)
    }
}

public enum Markdown {
    /// One line with its Markdown markers taken off.
    public static func plain(_ line: String) -> String {
        line.replacingOccurrences(of: #"^\s*(#{1,6}\s+|[-*+]\s+(\[[ xX]\]\s+)?|\d+[.)]\s+|>\s*)"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"!?\[([^\]]*)\]\([^)]*\)"#, with: "$1", options: .regularExpression)
            .replacingOccurrences(of: #"(\*\*|__|~~|`)"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }
}
