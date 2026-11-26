import Foundation

/// One thing an app said about where a note was taken: "Directory: ~/work/Tiro".
public struct Fact: Codable, Equatable, Sendable, Identifiable {
    /// Stable, for programs: "directory", "vault", "line".
    public var key: String
    /// For people.
    public var label: String
    public var value: String

    public var id: String { key }

    public init(_ key: String, _ label: String, _ value: String) {
        self.key = key
        self.label = label
        self.value = value
    }
}

/// What an interpreter made of an app's window.
public struct Interpretation: Equatable, Sendable {
    /// What was being looked at, better than the window's own title.
    public var title: String?
    public var subject: String?
    /// The document or folder itself.
    public var url: String?
    /// Goes back to it, when opening `url` wouldn't ("obsidian://…").
    public var reopen: String?
    public var facts: [Fact] = []
    /// What it says, when that's better than what's on screen (a note's whole file).
    public var text: String?

    public init() {}

    public mutating func add(_ key: String, _ label: String, _ value: String?) {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return }
        facts.append(Fact(key, label, value))
    }
}

extension NoteSource {
    public mutating func apply(_ found: Interpretation) {
        title = found.title ?? title
        subject = found.subject ?? subject
        url = found.url ?? url
        reopen = found.reopen ?? reopen
        if !found.facts.isEmpty { facts = found.facts }
    }

    public func fact(_ key: String) -> String? { facts?.first { $0.key == key }?.value }
}

/// Where a note may be taken back to. Notes are files anyone's tools can write, so only links that
/// show something, never ones that could run it.
public enum Reopen {
    private static let schemes: Set<String> = [
        "http", "https", "file", "obsidian", "vscode", "vscode-insiders", "cursor", "windsurf", "zed", "slack", "discord", "zotero", "message",
    ]

    public static func isSafe(_ link: String) -> Bool {
        guard let scheme = URL(string: link)?.scheme?.lowercased() else { return false }
        return schemes.contains(scheme)
    }
}

public enum Paths {
    /// "~/work/Tiro"
    public static func short(_ path: String, home: String = NSHomeDirectory()) -> String {
        if path == home { return "~" }
        return path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
    }

    /// Folders macOS guards with a question of its own.
    public static func isGuarded(_ path: String, home: String = NSHomeDirectory()) -> Bool {
        ["/Documents", "/Desktop", "/Downloads", "/Library/Mobile Documents", "/Library/CloudStorage"].contains { path == home + $0 || path.hasPrefix(home + $0 + "/") }
            || path.hasPrefix("/Volumes/")
    }
}

// MARK: - Terminals

/// A terminal's process, seen from outside.
public struct TerminalPane: Equatable, Sendable {
    public var tty: String
    /// When it last took input.
    public var usedAt: Date
    public var directory: String?
    /// The program in front and its arguments; nil at the prompt.
    public var command: [String]?

    public init(tty: String, usedAt: Date, directory: String? = nil, command: [String]? = nil) {
        self.tty = tty
        self.usedAt = usedAt
        self.directory = directory
        self.command = command
    }

    public var program: String? { command.flatMap(Commands.program) }
}

public enum Terminals {
    public static let bundles: Set<String> = [
        "com.apple.Terminal", "com.googlecode.iterm2", "com.mitchellh.ghostty", "com.superlogical.rex", "net.kovidgoyal.kitty",
        "com.github.wez.wezterm", "org.alacritty", "dev.warp.Warp-Stable", "co.zeit.hyper", "org.tabby",
    ]

    private static let shells: Set<String> = ["zsh", "bash", "fish", "sh", "nu", "dash", "ksh", "tcsh", "csh", "elvish", "xonsh", "pwsh", "login"]

    public static func isShell(_ name: String) -> Bool { shells.contains(name.hasPrefix("-") ? String(name.dropFirst()) : name) }

    /// Which of an app's panes the window is showing: the one its title names, else the one typed
    /// in last. A title names the directory or the program of the pane in front.
    public static func front(_ panes: [TerminalPane], title: String?) -> TerminalPane? {
        let title = title?.lowercased() ?? ""
        func score(_ pane: TerminalPane) -> Int {
            guard !title.isEmpty else { return 0 }
            var score = 0
            if let directory = pane.directory {
                let name = (directory as NSString).lastPathComponent.lowercased()
                if title.contains(Paths.short(directory).lowercased()) || title.contains(directory.lowercased()) { score += 3 }
                else if name.count > 2, words(title).contains(name) { score += 2 }
            }
            if let program = pane.program?.lowercased(), words(title).contains(program) { score += 2 }
            return score
        }
        return panes.map { ($0, score($0)) }.max { a, b in a.1 != b.1 ? a.1 < b.1 : a.0.usedAt < b.0.usedAt }?.0
    }

    private static func words(_ text: String) -> Set<String> {
        Set(text.split { !($0.isLetter || $0.isNumber || "-_.".contains($0)) }.map(String.init))
    }
}

/// Command lines as they can safely be written down.
public enum Commands {
    /// "swift" of /usr/bin/swift; what a script runner is running, rather than the runner.
    public static func program(_ command: [String]) -> String? {
        guard let first = command.first else { return nil }
        let name = (first as NSString).lastPathComponent
        let runners: Set<String> = ["node", "python", "python3", "ruby", "deno", "bun", "uv", "npx", "env"]
        if runners.contains(name.lowercased()), let script = command.dropFirst().first(where: { !$0.hasPrefix("-") && $0 != "run" }) {
            let base = (script as NSString).lastPathComponent
            // "index.js" says nothing; its package does.
            if ["index.js", "cli.js", "main.js", "main.py", "__main__.py", "cli.mjs"].contains(base) {
                let parts = script.split(separator: "/").map(String.init).filter { !["dist", "bin", "lib", "src", "build", "node_modules"].contains($0) }
                return parts.dropLast().last ?? base
            }
            return (base as NSString).deletingPathExtension
        }
        return name.hasPrefix("-") ? String(name.dropFirst()) : name
    }

    private static let secretName = try! NSRegularExpression(
        pattern: #"(?i)(token|secret|passw|pwd|api[-_]?key|apikey|auth|credential|private[-_]?key|cookie|session[-_]?id)"#)
    private static let secretValue = try! NSRegularExpression(
        pattern: #"(?i)^(sk|pk|rk|ghp|gho|ghs|github_pat|xox[abprs]|AKIA|AIza|ya29|eyJ)[-_A-Za-z0-9./+=]{8,}|^[A-Fa-f0-9]{32,}$|^(?=.*[0-9])(?=.*[A-Za-z])[A-Za-z0-9_\-+=]{40,}$"#)

    /// The command on one line, home folder shortened, anything that looks like a secret masked.
    public static func line(_ command: [String], limit: Int = 160, home: String = NSHomeDirectory()) -> String {
        var out: [String] = []
        var maskNext = false
        for (i, argument) in command.enumerated() {
            if i == 0 {
                out.append((argument as NSString).lastPathComponent)
                continue
            }
            if maskNext, !argument.hasPrefix("-") {
                out.append("•••")
                maskNext = false
                continue
            }
            maskNext = false
            if argument.hasPrefix("-"), !argument.contains("="), matches(secretName, argument) {
                out.append(argument)
                maskNext = true
            } else if ["-H", "--header", "-u", "--user", "-p"].contains(argument), ["curl", "http", "https", "xh", "wget", "mysql", "psql"].contains(out[0]) {
                out.append(argument)
                maskNext = true
            } else {
                out.append(mask(argument))
            }
        }
        let line = out.map { $0.replacingOccurrences(of: home, with: "~") }.map { $0.contains(" ") ? "\"\($0)\"" : $0 }
            .joined(separator: " ").replacingOccurrences(of: "\n", with: " ")
        return line.count > limit ? line.prefix(limit - 1) + "…" : line
    }

    private static func mask(_ argument: String) -> String {
        // NAME=value and --name=value
        if let equals = argument.firstIndex(of: "="), matches(secretName, String(argument[..<equals])) { return argument[...equals] + "•••" }
        // https://user:password@host
        if let range = argument.range(of: #"//[^/\s:@]+:[^/\s@]+@"#, options: .regularExpression) { return argument.replacingCharacters(in: range, with: "//•••@") }
        if argument.range(of: #"(?i)\b(bearer|basic)\s+\S+"#, options: .regularExpression) != nil {
            return argument.replacingOccurrences(of: #"(?i)\b(bearer|basic)\s+\S+"#, with: "$1 •••", options: .regularExpression)
        }
        let value = argument.firstIndex(of: "=").map { String(argument[argument.index(after: $0)...]) } ?? argument
        // A path is long and mixed too, but it's not a secret.
        if !value.contains("/"), matches(secretValue, value) { return argument.replacingOccurrences(of: value, with: "•••") }
        return argument
    }

    private static func matches(_ regex: NSRegularExpression, _ s: String) -> Bool {
        regex.firstMatch(in: s, range: NSRange(location: 0, length: (s as NSString).length)) != nil
    }

    /// The host an ssh (or mosh) command went to.
    public static func sshHost(_ command: [String]) -> String? {
        guard let name = command.first.map({ ($0 as NSString).lastPathComponent }), ["ssh", "mosh", "autossh", "et"].contains(name) else { return nil }
        let takesValue: Set<Character> = ["b", "c", "D", "E", "e", "F", "I", "i", "J", "L", "l", "m", "O", "o", "p", "Q", "R", "S", "W", "w"]
        var skip = false
        for argument in command.dropFirst() {
            if skip { skip = false; continue }
            if argument.hasPrefix("-") {
                skip = argument.count == 2 && argument.last.map(takesValue.contains) == true
                continue
            }
            return argument
        }
        return nil
    }
}

public enum Git {
    /// The branch in a HEAD file, or a short commit when there's none.
    public static func branch(head: String) -> String? {
        let head = head.trimmingCharacters(in: .whitespacesAndNewlines)
        if head.hasPrefix("ref: refs/heads/") { return String(head.dropFirst("ref: refs/heads/".count)) }
        return head.count >= 7 && head.allSatisfy(\.isHexDigit) ? String(head.prefix(7)) : nil
    }

    /// origin's address in a config file, as a page on the web, without credentials.
    public static func remote(config: String) -> String? {
        var inOrigin = false
        for line in config.split(separator: "\n").map({ $0.trimmingCharacters(in: .whitespaces) }) {
            if line.hasPrefix("[") { inOrigin = line == "[remote \"origin\"]" }
            if inOrigin, line.hasPrefix("url"), let equals = line.firstIndex(of: "=") {
                return web(line[line.index(after: equals)...].trimmingCharacters(in: .whitespaces))
            }
        }
        return nil
    }

    static func web(_ url: String) -> String {
        var url = url.hasSuffix(".git") ? String(url.dropLast(4)) : url
        if let range = url.range(of: #"^(ssh://)?[\w.-]+@"#, options: .regularExpression) {
            url = String(url[range.upperBound...])
            if let colon = url.firstIndex(of: ":") { url.replaceSubrange(colon...colon, with: "/") }
            return "https://" + url
        }
        return url.replacingOccurrences(of: #"//[^/@]+@"#, with: "//", options: .regularExpression)
    }
}

// MARK: - Obsidian

public enum Obsidian {
    public struct Vault: Equatable, Sendable {
        public var path: String
        public var isOpen: Bool
        public var name: String { (path as NSString).lastPathComponent }
    }

    /// The vaults in Obsidian's own obsidian.json, open ones first.
    public static func vaults(_ json: Data) -> [Vault] {
        guard let root = try? JSONSerialization.jsonObject(with: json) as? [String: Any], let vaults = root["vaults"] as? [String: [String: Any]] else { return [] }
        return vaults.values
            .compactMap { v in (v["path"] as? String).map { Vault(path: $0, isOpen: v["open"] as? Bool ?? false) } }
            .sorted { $0.isOpen != $1.isOpen ? $0.isOpen : $0.path < $1.path }
    }

    /// "Note - Vault - Obsidian v1.10.3"
    public static func parse(title: String, vaults: [String] = []) -> (note: String?, vault: String)? {
        guard let end = title.range(of: #" - Obsidian( v?[\d.]+)?$"#, options: .regularExpression) else { return nil }
        let rest = String(title[..<end.lowerBound])
        // Either name may have " - " in it; a vault we know settles it.
        for vault in vaults.sorted(by: { $0.count > $1.count }) {
            if rest == vault { return (nil, vault) }
            if rest.hasSuffix(" - " + vault) { return (String(rest.dropLast(vault.count + 3)), vault) }
        }
        guard let cut = rest.range(of: " - ", options: .backwards) else { return (nil, rest) }
        return (String(rest[..<cut.lowerBound]), String(rest[cut.upperBound...]))
    }

    /// The file in front, from a vault's workspace.json ("Folder/Note.md").
    public static func activeFile(_ workspace: Data) -> String? {
        guard let root = try? JSONSerialization.jsonObject(with: workspace) as? [String: Any], let active = root["active"] as? String else { return nil }
        func find(_ node: Any) -> [String: Any]? {
            if let dict = node as? [String: Any] {
                if dict["id"] as? String == active { return dict }
                for value in dict.values { if let hit = find(value) { return hit } }
            } else if let list = node as? [Any] {
                for value in list { if let hit = find(value) { return hit } }
            }
            return nil
        }
        let state = find(root)?["state"] as? [String: Any]
        return (state?["state"] as? [String: Any])?["file"] as? String
    }

    /// Recently opened files, newest first.
    public static func recentFiles(_ workspace: Data) -> [String] {
        (try? JSONSerialization.jsonObject(with: workspace) as? [String: Any])?["lastOpenFiles"] as? [String] ?? []
    }

    /// Does a file look like the note a title names?
    public static func matches(_ file: String, note: String) -> Bool {
        let name = (file as NSString).lastPathComponent
        return name == note || (name as NSString).deletingPathExtension == note
    }

    /// Opens the note again. By name alone when the path isn't known: Obsidian looks it up.
    public static func link(vault: String, file: String) -> String {
        var c = URLComponents()
        c.scheme = "obsidian"
        c.host = "open"
        c.queryItems = [URLQueryItem(name: "vault", value: vault), URLQueryItem(name: "file", value: file.hasSuffix(".md") ? String(file.dropLast(3)) : file)]
        return c.string?.replacingOccurrences(of: "+", with: "%2B") ?? ""
    }
}

// MARK: - Editors, documents, chats, videos

public enum Editors {
    /// Bundle to the scheme that opens a file at a line.
    public static let schemes: [String: String] = [
        "com.microsoft.VSCode": "vscode", "com.microsoft.VSCodeInsiders": "vscode-insiders", "com.todesktop.230313mzl4w4u92": "cursor",
        "com.exafunction.windsurf": "windsurf", "dev.zed.Zed": "zed",
    ]
    public static let others: Set<String> = ["com.apple.dt.Xcode", "com.sublimetext.4", "com.sublimetext.3", "com.panic.Nova", "com.barebones.bbedit", "com.macromates.TextMate", "com.neovide.neovide"]

    public static func isEditor(_ bundle: String) -> Bool { schemes[bundle] != nil || others.contains(bundle) }

    /// "Ln 12, Col 4", "Line: 12  Col: 4", "Line 12, Column 4"
    public static func line(in text: String) -> Int? {
        guard let range = text.range(of: #"(?i)\b(?:ln|line)[:\s]+(\d+)\b.{0,4}\bcol"#, options: .regularExpression) else { return nil }
        return Int(text[range].filter(\.isNumber))
    }

    public static func link(bundle: String, path: String, line: Int?) -> String? {
        guard let scheme = schemes[bundle], let encoded = path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else { return nil }
        return "\(scheme)://file\(encoded)" + (line.map { ":\($0)" } ?? "")
    }
}

public enum Documents {
    /// "Page 3 of 12", "3 of 12 pages"
    public static func page(in text: String) -> (page: Int, of: Int)? {
        guard let range = text.range(of: #"(?i)\bpage\s+(\d+)\s+(?:of|/)\s+(\d+)|\b(\d+)\s+of\s+(\d+)\s+pages?"#, options: .regularExpression) else { return nil }
        let numbers = text[range].split { !$0.isNumber }.compactMap { Int($0) }
        return numbers.count == 2 && numbers[0] >= 1 && numbers[0] <= numbers[1] ? (numbers[0], numbers[1]) : nil
    }
}

public enum Chats {
    /// "general (Channel) - Acme - Slack", "! Jane Doe (DM) - Acme - 1 new item - Slack"
    public static func slack(_ title: String) -> (name: String, kind: String?, workspace: String?)? {
        var parts = title.components(separatedBy: " - ")
        guard parts.last == "Slack", parts.count > 1 else { return nil }
        parts.removeLast()
        if parts.count > 2, parts.last?.range(of: #"^\d+ new items?$"#, options: .regularExpression) != nil { parts.removeLast() }
        let workspace = parts.count > 1 ? parts.removeLast() : nil
        var name = parts.joined(separator: " - ").replacingOccurrences(of: #"^[!*]\s+"#, with: "", options: .regularExpression)
        var kind: String?
        if let range = name.range(of: #" \((Channel|DM|Private channel|Group DM|Thread)\)$"#, options: .regularExpression) {
            kind = String(name[range].dropFirst(2).dropLast())
            name.removeSubrange(range)
        }
        return (name, kind, workspace)
    }

    /// "#general | Server - Discord", "Discord | #general | Server", "@friend - Discord"
    public static func discord(_ title: String) -> (name: String, server: String?)? {
        var text = title.replacingOccurrences(of: #"^\(\d+\)\s+"#, with: "", options: .regularExpression)
        if text.hasPrefix("Discord | ") { text.removeFirst("Discord | ".count) }
        if text.hasSuffix(" - Discord") { text.removeLast(" - Discord".count) }
        let parts = text.components(separatedBy: " | ")
        guard let name = parts.first, !name.isEmpty, name != "Discord", name != "Friends" else { return nil }
        return (name, parts.count > 1 ? parts[1...].joined(separator: " | ") : nil)
    }
}

public enum Videos {
    /// "11 minutes 7 seconds of 48 minutes 38 seconds" (what a player's slider says) in seconds.
    public static func position(_ text: String) -> (at: Int, of: Int)? {
        let halves = text.components(separatedBy: " of ")
        guard halves.count == 2, let at = seconds(halves[0]), let of = seconds(halves[1]), of > 0, at <= of else { return nil }
        return (at, of)
    }

    private static func seconds(_ text: String) -> Int? {
        var total = 0, found = false
        for (unit, scale) in [("hour", 3600), ("minute", 60), ("second", 1)] {
            if let range = text.range(of: #"(\d+)\s+"# + unit, options: .regularExpression), let n = Int(text[range].filter(\.isNumber)) {
                total += n * scale
                found = true
            }
        }
        return found ? total : nil
    }

    public static func clock(_ seconds: Int) -> String {
        let h = seconds / 3600, m = seconds / 60 % 60, s = seconds % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }

    /// The video's address at a moment of it.
    public static func link(_ url: String, at seconds: Int) -> String? {
        guard var c = URLComponents(string: url), let host = Page.host(of: url), ["youtube.com", "youtu.be"].contains(host) else { return nil }
        c.queryItems = (c.queryItems ?? []).filter { $0.name != "t" } + [URLQueryItem(name: "t", value: "\(seconds)s")]
        return c.string
    }
}
