import Foundation

/// What a web address says about the page by itself: whose site it is, what on that site, and
/// which address is "the same page" as another. Nothing is fetched.
public enum Page {
    public static func host(of url: String) -> String? {
        guard var host = URLComponents(string: url)?.host?.lowercased(), !host.isEmpty else { return nil }
        for prefix in ["www.", "m.", "mobile."] where host.hasPrefix(prefix) && host.split(separator: ".").count > 2 {
            host.removeFirst(prefix.count)
            break
        }
        return host
    }

    public struct Facts: Equatable, Sendable {
        public var site: String?
        public var subject: String?
    }

    private static let sites: [String: String] = [
        "github.com": "GitHub", "gist.github.com": "GitHub Gist", "gitlab.com": "GitLab", "arxiv.org": "arXiv",
        "youtube.com": "YouTube", "youtu.be": "YouTube", "wikipedia.org": "Wikipedia", "news.ycombinator.com": "Hacker News",
        "x.com": "Twitter", "twitter.com": "Twitter", "mobile.twitter.com": "Twitter", "mobile.x.com": "Twitter", "bsky.app": "Bluesky", "mastodon.social": "Mastodon", "reddit.com": "Reddit", "old.reddit.com": "Reddit",
        "stackoverflow.com": "Stack Overflow", "medium.com": "Medium", "docs.google.com": "Google Docs", "mail.google.com": "Gmail",
        "calendar.google.com": "Google Calendar", "drive.google.com": "Google Drive", "google.com": "Google", "scholar.google.com": "Google Scholar",
        "notion.so": "Notion", "notion.com": "Notion", "linear.app": "Linear", "figma.com": "Figma", "slack.com": "Slack", "app.slack.com": "Slack",
        "claude.ai": "Claude", "chatgpt.com": "ChatGPT", "huggingface.co": "Hugging Face", "openreview.net": "OpenReview",
        "nytimes.com": "The New York Times", "newyorker.com": "The New Yorker", "theatlantic.com": "The Atlantic", "theguardian.com": "The Guardian",
        "economist.com": "The Economist", "ft.com": "Financial Times", "wsj.com": "The Wall Street Journal", "bbc.com": "BBC", "bbc.co.uk": "BBC",
        "developer.apple.com": "Apple Developer", "developer.mozilla.org": "MDN", "npmjs.com": "npm", "pypi.org": "PyPI", "crates.io": "crates.io",
        "lobste.rs": "Lobsters", "goodreads.com": "Goodreads", "amazon.com": "Amazon", "linkedin.com": "LinkedIn", "nature.com": "Nature",
    ]

    public static func siteName(host: String) -> String {
        if let name = sites[host] { return name }
        // en.wikipedia.org → wikipedia.org
        let parts = host.split(separator: ".")
        if parts.count > 2, let name = sites[parts.suffix(2).joined(separator: ".")], ["wikipedia.org", "reddit.com", "medium.com", "slack.com"].contains(parts.suffix(2).joined(separator: ".")) {
            return name
        }
        return host
    }

    public static func facts(url: String) -> Facts {
        guard let components = URLComponents(string: url), let host = host(of: url) else { return Facts() }
        let path = components.path.split(separator: "/").map { $0.removingPercentEncoding ?? String($0) }
        func query(_ name: String) -> String? { components.queryItems?.first { $0.name == name }?.value }
        var facts = Facts(site: siteName(host: host), subject: nil)

        switch host {
        case "github.com", "gitlab.com":
            let reserved: Set<String> = ["search", "settings", "notifications", "topics", "trending", "explore", "marketplace", "orgs", "features", "login"]
            guard path.count >= 2, !reserved.contains(path[0]) else { break }
            let repo = "\(path[0])/\(path[1])"
            facts.subject = repo
            if path.count >= 4 {
                switch path[2] {
                case "issues": facts.subject = "\(repo) issue #\(path[3])"
                case "pull": facts.subject = "\(repo) PR #\(path[3])"
                case "discussions": facts.subject = "\(repo) discussion #\(path[3])"
                case "commit": facts.subject = "\(repo) commit \(path[3].prefix(7))"
                case "blob" where path.count >= 5: facts.subject = "\(repo) \(path[4...].joined(separator: "/"))"
                default: break
                }
            }
        case "arxiv.org":
            if path.count >= 2, ["abs", "pdf", "html"].contains(path[0]) {
                var id = path[1...].joined(separator: "/")
                if id.hasSuffix(".pdf") { id.removeLast(4) }
                facts.subject = "arXiv:\(id)"
            }
        case "youtube.com":
            if let v = query("v") { facts.subject = "video \(v)" }
            else if path.first == "shorts", path.count > 1 { facts.subject = "short \(path[1])" }
            else if let channel = path.first, channel.hasPrefix("@") { facts.subject = channel }
        case "youtu.be":
            if let v = path.first { facts.subject = "video \(v)" }
        case "news.ycombinator.com":
            if path.first == "item", let id = query("id") { facts.subject = "item \(id)" }
        case "x.com", "twitter.com", "bsky.app":
            let handle = host == "bsky.app" ? (path.first == "profile" && path.count > 1 ? path[1] : nil) : path.first
            if let handle, !["home", "explore", "search", "i", "notifications", "messages", "settings"].contains(handle) { facts.subject = "@\(handle)" }
        case "reddit.com", "old.reddit.com":
            if path.first == "r", path.count > 1 { facts.subject = "r/\(path[1])" }
            else if ["u", "user"].contains(path.first ?? ""), path.count > 1 { facts.subject = "u/\(path[1])" }
        case "docs.google.com":
            switch path.first {
            case "spreadsheets": facts.site = "Google Sheets"
            case "presentation": facts.site = "Google Slides"
            case "forms": facts.site = "Google Forms"
            default: break
            }
        case "huggingface.co":
            if path.count >= 2 {
                facts.subject = ["datasets", "spaces", "papers"].contains(path[0]) ? path.prefix(3).dropFirst().joined(separator: "/") : "\(path[0])/\(path[1])"
            }
        default:
            if host.hasSuffix("wikipedia.org"), path.first == "wiki", path.count > 1 {
                facts.subject = path[1...].joined(separator: "/").replacingOccurrences(of: "_", with: " ")
            } else if path.last?.lowercased().hasSuffix(".pdf") == true {
                facts.subject = path.last
            }
        }
        return facts
    }

    /// The page's title from a browser window's: without the browser's name and profile, unread
    /// counts, and the site's own name repeated at the end.
    public static func cleanTitle(_ raw: String, site: String? = nil) -> String {
        var title = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        // "Page - Google Chrome - Work", "Page — Mozilla Firefox", "Page — Zen Browser"
        title = title.replacingOccurrences(
            of: #"\s+[-–—]\s+(Audio playing\s+[-–—]\s+)?(Google Chrome|Chromium|Brave|Microsoft Edge|Vivaldi|Opera|Arc|Mozilla Firefox|Firefox|Zen Browser|Zen)(\s+[-–—(].*)?$"#,
            with: "", options: .regularExpression)
        title = title.replacingOccurrences(of: #"^\(\d+\+?\)\s+"#, with: "", options: .regularExpression)
        if let site, !site.isEmpty {
            // Twitter's pages still call it X.
            for name in site == "Twitter" ? [site, "X"] : [site] {
                let escaped = NSRegularExpression.escapedPattern(for: name)
                let shorter = title.replacingOccurrences(of: #"\s+[-–—|·•:/]\s+"# + escaped + "$", with: "", options: [.regularExpression, .caseInsensitive])
                if !shorter.isEmpty { title = shorter }
            }
            if site == "Twitter" { title = twitter(title) }
        }
        return title
    }

    /// "Someone on X: …" as it was: "Someone on Twitter: …".
    public static func twitter(_ title: String) -> String {
        title.replacingOccurrences(of: #"\bon X: "#, with: "on Twitter: ", options: .regularExpression)
    }

    public static func isTwitter(host: String?) -> Bool {
        guard let host else { return false }
        return ["x.com", "twitter.com", "mobile.x.com", "mobile.twitter.com"].contains(host)
    }

    /// "Title - Works in Progress Magazine" on worksinprogress.co: without the site's name, when
    /// the last part names the site the address is on.
    public static func withoutSiteName(_ title: String, url: String) -> String {
        guard let host = host(of: url), let range = title.range(of: #"\s+[-–—|·•]\s+[^-–—|·•]{2,60}$"#, options: [.regularExpression, .backwards]) else { return title }
        func letters(_ s: some StringProtocol) -> String { s.lowercased().filter { $0.isLetter || $0.isNumber } }
        let name = letters(title[range]), label = letters(host.split(separator: ".").dropLast().last ?? "")
        guard label.count >= 3, name.contains(label) || label.contains(name) else { return title }
        let rest = title[..<range.lowerBound]
        return rest.count >= 8 ? String(rest) : title
    }

    private static let tracking: Set<String> = [
        "fbclid", "gclid", "dclid", "msclkid", "mc_cid", "mc_eid", "igshid", "ref", "ref_src", "ref_url", "si", "spm", "feature", "_hsenc", "_hsmi",
    ]

    /// Equal for two addresses that are the same page: no scheme, "www.", fragment or tracking.
    public static func key(_ url: String) -> String {
        guard let c = URLComponents(string: url) else { return url }
        if c.scheme == "file" { return c.path }
        guard let host = host(of: url) else { return url }
        let query = (c.queryItems ?? [])
            .filter { !tracking.contains($0.name.lowercased()) && !$0.name.lowercased().hasPrefix("utm_") }
            .sorted { $0.name < $1.name }
            .map { "\($0.name)=\($0.value ?? "")" }
            .joined(separator: "&")
        var path = c.path
        while path.hasSuffix("/") { path.removeLast() }
        return host + path + (query.isEmpty ? "" : "?" + query)
    }

    /// The page's address with a text fragment, so opening it scrolls to what was selected.
    public static func link(_ url: String, to quote: String?) -> String {
        guard url.hasPrefix("http"), let quote else { return url }
        // One line of it: a fragment must match within the page's text, and breaks rarely do.
        let line = quote.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.first { $0.count > 2 } ?? ""
        let words = line.split(separator: " ").map(String.init)
        guard !words.isEmpty else { return url }
        func encode(_ s: String) -> String {
            s.addingPercentEncoding(withAllowedCharacters: CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "._~"))) ?? ""
        }
        let fragment = words.count <= 12
            ? encode(words.joined(separator: " "))
            : encode(words.prefix(5).joined(separator: " ")) + "," + encode(words.suffix(5).joined(separator: " "))
        let base = url.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? url
        return base + "#:~:text=" + fragment
    }

    /// Fill in what the address and window title say, without overwriting what's already known.
    public static func annotate(_ source: inout NoteSource) {
        guard source.kind == .web, let url = source.url else { return }
        let facts = facts(url: url)
        source.site = source.site ?? facts.site
        source.subject = source.subject ?? facts.subject
        if let raw = source.title ?? source.window {
            let clean = cleanTitle(raw, site: source.site)
            source.title = clean.isEmpty ? nil : clean
        }
    }
}

/// Apps whose windows are never pictured or read, whatever the settings say.
public enum Privacy {
    private static let secretive = [
        "com.1password", "com.agilebits", "com.bitwarden", "com.dashlane", "com.lastpass", "org.keepassxc", "com.apple.keychainaccess", "com.apple.Passwords",
    ]

    public static func isSecretive(bundle: String?) -> Bool {
        guard let bundle else { return false }
        return secretive.contains { bundle.lowercased().hasPrefix($0.lowercased()) }
    }
}
