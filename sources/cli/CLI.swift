import Foundation
import TiroCore

/// Reads the library straight from disk, so it works whether or not Tiro is running. Only `open`
/// and `new` talk to the app.
struct CLI {
    private let library = Library.standard()

    func run(_ arguments: [String]) throws {
        guard let name = arguments.first else { return print(Help.main) }
        let rest = Array(arguments.dropFirst())
        if rest.contains("--help") || rest.contains("-h") { return print(Help.main) }
        switch name {
        case "search", "find": try search(rest)
        case "list", "ls": try list(rest)
        case "show", "cat": try show(rest)
        case "day": try day(rest)
        case "days", "calendar": try days(rest)
        case "places", "sites", "apps": try places(rest, only: name)
        case "tags": try tags(rest)
        case "page": try page(rest)
        case "add": try add(rest)
        case "edit": try edit(rest)
        case "tag": try tag(rest)
        case "rm", "remove", "delete": try remove(rest)
        case "screenshot", "images": try images(rest)
        case "path": try path(rest)
        case "open": try open(rest)
        case "new": try new(rest)
        case "reindex": try reindex(rest)
        case "skill": print(Skill.text)
        case "help", "--help", "-h": print(Help.main)
        case "version", "--version", "-v": print(Help.version)
        default: throw CLIError.usage("unknown command '\(name)'. Run 'tiro help'.")
        }
    }

    // MARK: - Finding

    private func search(_ raw: [String]) throws {
        var args = Arguments(raw)
        let json = args.flag("--json")
        let full = args.flag("--full")
        let limit = try args.number("--limit") ?? 20
        var query = try filters(&args)
        let words = try args.rest()
        merge(Query(words.map(requote).joined(separator: " ")), into: &query)
        guard !query.isEmpty else { throw CLIError.usage("search for what? e.g. tiro search \"attention\" --site arxiv.org") }
        output(try index().search(query, limit: limit), json: json, full: full, empty: "No notes match")
    }

    private func list(_ raw: [String]) throws {
        var args = Arguments(raw)
        let json = args.flag("--json")
        let full = args.flag("--full")
        let limit = try args.number("--limit") ?? 20
        let query = try filters(&args)
        try args.none()
        output(try index().search(query, limit: limit), json: json, full: full, empty: "No notes")
    }

    /// A day's notes as one Markdown page, oldest first.
    private func day(_ raw: [String]) throws {
        var args = Arguments(raw)
        let json = args.flag("--json")
        let page = args.flag("--page")
        let name = try args.one("a day", or: "today")
        guard let span = When.span(name) else { throw CLIError.usage("'\(name)' isn't a day (today, yesterday, monday, 2026-11-25)") }
        var query = Query()
        query.from = span.start
        query.until = span.end
        let notes = try index().search(query, limit: 10_000).map(\.note).sorted { $0.createdAt < $1.createdAt }
        if json { return print(Export.json(notes.map { Export.record($0, in: library, full: page) })) }
        print("# \(span.start.formatted(date: .complete, time: .omitted))\n")
        print(notes.isEmpty ? "No notes." : notes.map { Export.markdown($0, in: library, page: page) }.joined(separator: "\n\n"))
    }

    /// How many notes each day has.
    private func days(_ raw: [String]) throws {
        var args = Arguments(raw)
        let json = args.flag("--json")
        let month = try args.option("--month")
        var query = try filters(&args)
        try args.none()
        if let month {
            guard let span = When.span(month) else { throw CLIError.usage("--month needs a month like 2026-11") }
            query.from = span.start
            query.until = span.end
        }
        let counts = try index().days(query).sorted { $0.key > $1.key }
        if json {
            struct Day: Encodable { let day: String; let notes: Int }
            return print(Export.json(counts.map { Day(day: $0.key, notes: $0.value) }))
        }
        if counts.isEmpty { return print("No notes") }
        for (day, count) in counts { print("\(day)  \(String(repeating: "●", count: min(count, 24))) \(count)") }
    }

    private func places(_ raw: [String], only: String) throws {
        var args = Arguments(raw)
        let json = args.flag("--json")
        let query = try filters(&args)
        try args.none()
        let places = try index().places(query).filter {
            only == "sites" ? $0.kind == .web : (only == "apps" ? $0.kind == .app : true)
        }
        if json {
            struct Entry: Encodable { let name: String; let kind: String; let host: String?; let bundle: String?; let notes: Int; let latest: Date }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            encoder.dateEncodingStrategy = .iso8601
            let entries = places.map { Entry(name: $0.name, kind: $0.kind.rawValue, host: $0.host, bundle: $0.bundle, notes: $0.count, latest: $0.latest) }
            return print(String(decoding: try encoder.encode(entries), as: UTF8.self))
        }
        if places.isEmpty { return print("No notes") }
        for place in places {
            let detail = [place.host, place.kind == .app ? place.bundle : nil].compactMap { $0 }.first { $0 != place.name }
            print(String(format: "%5d  ", place.count) + place.name + (detail.map { "  (\($0))" } ?? ""))
        }
    }

    private func tags(_ raw: [String]) throws {
        var args = Arguments(raw)
        let json = args.flag("--json")
        let query = try filters(&args)
        try args.none()
        let tags = try index().tags(query)
        if json {
            struct Entry: Encodable { let tag: String; let notes: Int }
            return print(Export.json(tags.map { Entry(tag: $0.tag, notes: $0.count) }))
        }
        if tags.isEmpty { return print("No tags") }
        for (tag, count) in tags { print(String(format: "%5d  #%@", count, tag)) }
    }

    /// Every note taken on one page, whatever its tracking parameters.
    private func page(_ raw: [String]) throws {
        var args = Arguments(raw)
        let json = args.flag("--json")
        var query = Query()
        query.pageURL = try args.one("a URL")
        output(try index().search(query), json: json, full: false, empty: "No notes on that page")
    }

    // MARK: - One note

    private func show(_ raw: [String]) throws {
        var args = Arguments(raw)
        let format = args.flag("--json") ? "json" : (try args.option("--format") ?? "markdown")
        let page = args.flag("--page")
        let note = try note(try args.one("an id, or 'latest'", or: "latest"))
        switch format {
        case "json": print(Export.json(Export.record(note, in: library, full: page)))
        case "markdown", "md":
            print("\(note.createdAt.formatted(date: .complete, time: .omitted))\n")
            print(Export.markdown(note, in: library, page: page))
        case "text", "txt": print(note.text)
        default: throw CLIError.usage("--format is markdown, text or json")
        }
    }

    private func images(_ raw: [String]) throws {
        var args = Arguments(raw)
        let all = args.flag("--all")
        let urls = library.imageURLs(of: try note(try args.one("an id, or 'latest'", or: "latest")))
        guard let first = urls.first else { throw CLIError("that note has no screenshot") }
        print((all ? urls : [first]).map(\.path).joined(separator: "\n"))
    }

    private func path(_ raw: [String]) throws {
        var args = Arguments(raw)
        guard let reference = try args.rest().first else { return print(library.root.path) }
        print(library.folder(for: try note(reference)).path)
    }

    // MARK: - Changing

    private func add(_ raw: [String]) throws {
        var args = Arguments(raw)
        let json = args.flag("--json")
        let url = try args.option("--url")
        let title = try args.option("--title")
        let quote = try args.option("--quote")
        let tags = try args.options("--tag")
        let pictures = try args.options("--image")
        var text = try args.rest().joined(separator: " ")
        if text == "-" { text = readAll() }
        guard !text.isEmpty || url != nil || quote != nil else { throw CLIError.usage("add what? e.g. tiro add \"a thought\" --tag idea") }

        var source = NoteSource(kind: url == nil ? .manual : .web, url: url, title: title)
        Page.annotate(&source)
        var note = Note(text: text, source: source, quote: quote, extraTags: tags.map(cleanTag))
        for path in pictures {
            let file = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
            let name = "clip-\(note.images.count + 1).\(file.pathExtension.lowercased())"
            guard let data = try? Data(contentsOf: file) else { throw CLIError("can't read \(path)") }
            try library.attach(data, named: name, to: note)
            note.images.append(name)
        }
        try library.write(note)
        print(json ? Export.json(Export.record(note, in: library)) : note.id)
    }

    private func edit(_ raw: [String]) throws {
        var args = Arguments(raw)
        let text = try args.option("--text")
        let append = try args.option("--append")
        var note = try note(try args.one("an id, or 'latest'"))
        guard (text == nil) != (append == nil) else { throw CLIError.usage("pass either --text or --append") }
        if let text { note.text = text == "-" ? readAll() : text }
        if let append { note.text += (note.isBlank ? "" : "\n\n") + (append == "-" ? readAll() : append) }
        note.updatedAt = Date()
        try library.write(note)
        print("Updated \(note.id)")
    }

    private func tag(_ raw: [String]) throws {
        var args = Arguments(raw)
        let rest = try args.rest()
        guard rest.count > 1 else { throw CLIError.usage("tiro tag <id> +paper -todo") }
        var note = try note(rest[0])
        for change in rest.dropFirst() {
            let tag = cleanTag(change)
            note.extraTags.removeAll { $0.lowercased() == tag }
            if change.hasPrefix("-") {
                if Tags.inText(note.text).contains(tag) { warn("#\(tag) is written in the note itself; edit the text to take it off") }
            } else {
                note.extraTags.append(tag)
            }
        }
        note.updatedAt = Date()
        try library.write(note)
        print(note.tags.isEmpty ? "No tags" : note.tags.map { "#\($0)" }.joined(separator: " "))
    }

    private func remove(_ raw: [String]) throws {
        var args = Arguments(raw)
        let reference = try args.one("an id")
        // Deleting by position is too easy to get wrong.
        guard reference != "latest" else { throw CLIError.usage("name the note to remove by its id") }
        let note = try note(reference)
        try library.trash(note)
        print("Moved \(note.id) to the Trash: \(note.headline)")
    }

    // MARK: - The app

    private func open(_ raw: [String]) throws {
        var args = Arguments(raw)
        let rest = try args.rest()
        guard let reference = rest.first else { return try openURL("tiro://library") }
        if let span = When.span(reference) { return try openURL("tiro://day/\(When.dayName(span.start))") }
        try openURL("tiro://note/\(try note(reference).id)")
    }

    private func new(_ raw: [String]) throws {
        var args = Arguments(raw)
        try args.none()
        try openURL("tiro://new")
    }

    private func openURL(_ url: String) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        process.arguments = ["-g", url]
        if url != "tiro://new" { process.arguments = [url] }
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw CLIError("Tiro isn't installed (nothing opens tiro:// links)") }
    }

    private func reindex(_ raw: [String]) throws {
        var args = Arguments(raw)
        try args.none()
        for suffix in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: library.indexURL.path + suffix) }
        print("\(try index().count()) notes")
    }

    // MARK: - Shared

    private func index() throws -> Index {
        // Not a typo'd TIRO_HOME quietly looking like an empty library.
        if !FileManager.default.fileExists(atPath: library.root.path) { warn("(no library yet at \(library.root.path))") }
        let index = try Index(library: library, inMemory: !FileManager.default.fileExists(atPath: library.root.path))
        try index.sync()
        return index
    }

    private func note(_ reference: String) throws -> Note {
        let index = try index()
        if ["latest", "last"].contains(reference.lowercased()) {
            guard let note = try index.search(Query(), limit: 1).first?.note else { throw CLIError("no notes yet") }
            return note
        }
        let found = try index.notes(idPrefix: reference)
        switch found.count {
        case 1: return found[0]
        case 0: throw CLIError("no note '\(reference)'")
        default:
            let list = found.prefix(5).map { "  \($0.id)  \($0.headline)" }.joined(separator: "\n")
            throw CLIError("'\(reference)' could be \(found.count) notes:\n\(list)")
        }
    }

    private func filters(_ args: inout Arguments) throws -> Query {
        var parts: [String] = []
        for (option, key) in [("--site", "site"), ("--app", "app"), ("--place", "in"), ("--tag", "tag"), ("--has", "has"), ("--page", "page")] {
            for value in try args.options(option) { parts.append("\(key):\"\(value)\"") }
        }
        for (option, key) in [("--on", "on"), ("--day", "on"), ("--since", "since"), ("--after", "after"), ("--until", "until"), ("--before", "before")] {
            guard let value = try args.option(option) else { continue }
            guard When.span(value) != nil else { throw CLIError.usage("\(option): '\(value)' isn't a date (today, monday, 7d, 2026-11, 2026-11-25)") }
            parts.append("\(key):\"\(value)\"")
        }
        return Query(parts.joined(separator: " "))
    }

    private func merge(_ other: Query, into query: inout Query) {
        query.terms += other.terms
        query.excluded += other.excluded
        query.places += other.places
        query.tags += other.tags
        query.has.formUnion(other.has)
        query.pageURL = other.pageURL ?? query.pageURL
        query.from = other.from ?? query.from
        query.until = other.until ?? query.until
    }

    /// The shell took the quotes off `"scaled dot product"`; a word with spaces in it was a phrase.
    private func requote(_ word: String) -> String {
        guard word.contains(" "), !word.contains("\""), !word.contains(":") else { return word }
        // `tiro search "attention #paper"` is a whole query in one argument, not a phrase.
        let parts = word.split(separator: " ")
        return parts.contains { $0.hasPrefix("#") || $0.hasPrefix("-") } ? word : "\"\(word)\""
    }

    private func cleanTag(_ raw: String) -> String {
        raw.trimmingCharacters(in: CharacterSet(charactersIn: "+-# ")).lowercased().replacingOccurrences(of: " ", with: "-")
    }

    private func readAll() -> String {
        String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self).trimmingCharacters(in: .newlines)
    }

    private func output(_ hits: [Hit], json: Bool, full: Bool, empty: String) {
        if json { return print(Export.json(hits.map { Export.record($0.note, in: library, hit: $0, full: full) })) }
        if hits.isEmpty { return print(empty) }
        for hit in hits { print(line(hit)) }
    }

    /// Two lines: what and where, then the matched words (or what was being read).
    private func line(_ hit: Hit) -> String {
        let note = hit.note
        let c = Calendar.current.dateComponents([.hour, .minute], from: note.createdAt)
        let when = When.dayName(note.createdAt) + String(format: " %02d:%02d", c.hour ?? 0, c.minute ?? 0)
        var out = "\(note.id)  \(when)  [\(note.source.place)]  \(clip(note.headline, 80))"
        if let snippet = hit.snippet, let field = hit.field, !(field == .note && note.text.split(separator: "\n").count == 1) {
            let text = snippet.runs.map { $0.matched && isTerminal ? "\u{1B}[1m\($0.text)\u{1B}[22m" : $0.text }.joined()
            out += "\n          \(field.rawValue): \(text)"
        } else if let reading = note.source.reading, reading != note.headline {
            out += "\n          \(clip(reading, 100))"
        }
        return out
    }

    private var isTerminal: Bool { isatty(STDOUT_FILENO) == 1 }

    private func clip(_ text: String, _ length: Int) -> String {
        let flat = text.replacingOccurrences(of: "\n", with: " ")
        return flat.count > length ? flat.prefix(length - 1) + "…" : flat
    }
}
