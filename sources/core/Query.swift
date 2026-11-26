import Foundation

/// What to look for: words, and filters that narrow where and when.
///
///     attention "scaled dot" -softmax site:arxiv.org after:7d #paper has:quote
public struct Query: Equatable, Sendable {
    public enum Has: String, Sendable { case text, quote, image, page }

    /// Words and "phrases" to find; every one must match.
    public var terms: [String] = []
    public var excluded: [String] = []
    /// Matches the site's name or host, or the app's name or bundle id.
    public var places: [String] = []
    public var tags: [String] = []
    /// The exact page, whatever its fragment or tracking parameters.
    public var pageURL: String?
    /// From the start of this moment…
    public var from: Date?
    /// …up to but not including this one.
    public var until: Date?
    public var has: Set<Has> = []

    public init() {}

    public var isEmpty: Bool { self == Query() }
    public var hasWords: Bool { !terms.isEmpty || !excluded.isEmpty }

    public init(_ text: String, now: Date = Date(), calendar: Calendar = .current) {
        for token in Self.tokens(text) {
            if !token.quoted, token.text.hasPrefix("#"), token.text.count > 1 {
                tags.append(String(token.text.dropFirst()).lowercased())
                continue
            }
            if !token.quoted, let colon = token.text.firstIndex(of: ":"), colon != token.text.startIndex {
                let key = token.text[..<colon].lowercased()
                let value = String(token.text[token.text.index(after: colon)...])
                if !value.isEmpty, apply(key: key, value: value, now: now, calendar: calendar) { continue }
            }
            if !token.quoted, token.text.hasPrefix("-"), token.text.count > 1 {
                excluded.append(String(token.text.dropFirst()))
            } else {
                terms.append(token.text)
            }
        }
    }

    private mutating func apply(key: String, value: String, now: Date, calendar: Calendar) -> Bool {
        switch key {
        case "site", "app", "from", "in":
            places.append(value)
        case "tag":
            tags.append(value.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "#")))
        case "page", "url":
            pageURL = value
        case "on", "day", "date":
            guard let span = When.span(value, now: now, calendar: calendar) else { return false }
            from = span.start
            until = span.end
        case "after", "since":
            guard let span = When.span(value, now: now, calendar: calendar) else { return false }
            from = span.start
        case "before", "until":
            guard let span = When.span(value, now: now, calendar: calendar) else { return false }
            until = span.start
        case "has":
            switch value.lowercased() {
            case "text", "note": has.insert(.text)
            case "quote", "selection": has.insert(.quote)
            case "image", "screenshot", "clip", "picture": has.insert(.image)
            case "page": has.insert(.page)
            default: return false
            }
        default:
            return false
        }
        return true
    }

    /// Split on spaces, keeping "quoted phrases" (and key:"quoted values") whole.
    private static func tokens(_ text: String) -> [(text: String, quoted: Bool)] {
        var out: [(String, Bool)] = []
        var current = ""
        var inQuotes = false
        var startedQuoted = false
        func isQuote(_ c: Character) -> Bool { c == "\"" || c == "“" || c == "”" }
        for c in text {
            if isQuote(c) {
                if !inQuotes, current.isEmpty { startedQuoted = true }
                inQuotes.toggle()
            } else if c.isWhitespace, !inQuotes {
                if !current.isEmpty { out.append((current, startedQuoted)) }
                current = ""
                startedQuoted = false
            } else {
                current.append(c)
            }
        }
        if !current.isEmpty { out.append((current, startedQuoted)) }
        return out
    }

    /// The words as an FTS5 expression: each matched as a prefix, phrases in order.
    var match: String? {
        func quoted(_ s: String) -> String { "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
        // FTS5 drops punctuation; a term that is only punctuation would match nothing.
        func usable(_ s: String) -> Bool { s.unicodeScalars.contains { CharacterSet.alphanumerics.contains($0) } }
        let yes = terms.filter(usable).map { $0.contains(" ") ? quoted($0) : quoted($0) + "*" }
        guard !yes.isEmpty else { return nil }
        let no = excluded.filter(usable).map(quoted)
        return yes.joined(separator: " AND ") + no.map { " NOT \($0)" }.joined()
    }
}

/// Days and spans people write: "today", "yesterday", "monday", "7d", "2026-11", "2026-11-25".
public enum When {
    public static func span(_ text: String, now: Date = Date(), calendar: Calendar = .current) -> DateInterval? {
        let value = text.lowercased().trimmingCharacters(in: .whitespaces)
        let today = calendar.startOfDay(for: now)
        func day(_ start: Date) -> DateInterval? {
            calendar.date(byAdding: .day, value: 1, to: start).map { DateInterval(start: start, end: $0) }
        }
        switch value {
        case "today": return day(today)
        case "yesterday": return calendar.date(byAdding: .day, value: -1, to: today).flatMap(day)
        default: break
        }
        // "7d": from seven days ago until now.
        if let unit = value.last, let n = Int(value.dropLast()), n >= 0 {
            let parts: [Character: (Calendar.Component, Int)] = ["h": (.hour, 1), "d": (.day, 1), "w": (.day, 7), "m": (.month, 1), "y": (.year, 1)]
            if let (component, scale) = parts[unit], let start = calendar.date(byAdding: component, value: -n * scale, to: unit == "h" ? now : today) {
                return DateInterval(start: min(start, now), end: max(now, start).addingTimeInterval(1))
            }
        }
        let weekdays = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]
        if let index = weekdays.firstIndex(where: { $0 == value || String($0.prefix(3)) == value }) {
            let back = (calendar.component(.weekday, from: today) - (index + 1) + 7) % 7
            return calendar.date(byAdding: .day, value: -back, to: today).flatMap(day)
        }
        let numbers = value.split(separator: "-").map { Int($0) }
        guard numbers.allSatisfy({ $0 != nil }), let year = numbers.first ?? nil, year > 1000 else { return nil }
        var components = DateComponents(year: year, month: 1, day: 1)
        if numbers.count > 1 { components.month = numbers[1] }
        if numbers.count > 2 { components.day = numbers[2] }
        guard numbers.count <= 3, (1...12).contains(components.month!), (1...31).contains(components.day!),
              let start = calendar.date(from: components), calendar.component(.month, from: start) == components.month else { return nil }
        let unit: Calendar.Component = numbers.count == 1 ? .year : (numbers.count == 2 ? .month : .day)
        return calendar.date(byAdding: unit, value: 1, to: start).map { DateInterval(start: start, end: $0) }
    }

    /// "2026-11-25" in the user's own time zone.
    public static func dayName(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}

/// How dark a day's square is: the more notes, the more ink.
public enum Heat {
    public static func level(_ count: Int) -> Int {
        switch count {
        case ..<1: return 0
        case 1...2: return 1
        case 3...5: return 2
        case 6...9: return 3
        default: return 4
        }
    }
}
