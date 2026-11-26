import AppKit
import TiroCore

/// What an interpreter has to go on: the window, and ways to ask more of it.
struct AppWindow {
    let pid: pid_t
    let bundle: String
    /// The window's title, as the app wrote it.
    let title: String?
    /// The page or document the window says it shows.
    let url: String?
    /// The words on the window's controls, front to back, up to a limit. Read only if asked for.
    let labels: () -> [String]
    /// What sliders and steppers say their value is.
    let values: () -> [String]
}

/// Reads one family of apps: from a window to what it means. Runs off the main thread, with about
/// a second to spend, and never puts anything on screen.
protocol Interpreter {
    static func reads(_ bundle: String) -> Bool
    static func interpret(_ window: AppWindow) -> Interpretation?
}

enum Interpreters {
    /// Every one there is. To add an app, write a type and list it here; parsing that can be
    /// tested without the app belongs in TiroCore.
    static let all: [Interpreter.Type] = [
        TerminalInterpreter.self, ObsidianInterpreter.self, EditorInterpreter.self, FinderInterpreter.self,
        ChatInterpreter.self, VideoInterpreter.self, DocumentInterpreter.self,
    ]

    /// What the first interpreter that knows this app makes of it.
    static func interpret(_ window: AppWindow) -> Interpretation? {
        for interpreter in all where interpreter.reads(window.bundle) {
            if let found = interpreter.interpret(window) { return found }
        }
        return nil
    }
}

extension Interpretation {
    /// The repository a folder belongs to.
    mutating func addRepository(around directory: String) {
        guard let repository = Repository.around(directory) else { return }
        let name = (repository.root as NSString).lastPathComponent
        add("repository", "Repository", name)
        add("branch", "Branch", repository.branch)
        add("remote", "Remote", repository.remote)
        subject = repository.branch.map { "\(name) on \($0)" } ?? name
    }
}

/// Terminals: the directory, the program in front, the repository, where ssh went.
enum TerminalInterpreter: Interpreter {
    static func reads(_ bundle: String) -> Bool { Terminals.bundles.contains(bundle) }

    static func interpret(_ window: AppWindow) -> Interpretation? {
        let processes = Processes()
        var roots = [window.pid]
        // Rex's panes belong to its server, not the app.
        if window.bundle == "com.superlogical.rex" {
            roots += processes.named("rex").filter { Processes.path(of: $0)?.contains("Rex Server.app") == true }
        }
        guard let pane = Terminals.front(processes.panes(under: roots), title: window.title) else { return nil }
        var found = Interpretation()
        var directory = pane.directory, program = pane.program, command = pane.command

        if program == "tmux", let inside = tmux(pane.tty) {
            directory = inside.directory
            program = Terminals.isShell(inside.command) ? nil : inside.command
            command = program.map { [$0] }
            found.add("tmux", "tmux", inside.session)
        }
        let host = pane.command.flatMap(Commands.sshHost)
        if let directory, host == nil {
            let short = Paths.short(directory)
            found.add("directory", "Directory", short)
            found.title = program.map { "\($0) in \(short)" } ?? short
            found.url = URL(fileURLWithPath: directory, isDirectory: true).absoluteString
        }
        found.add("host", "Host", host)
        if let host { found.title = "\(program ?? "ssh") to \(host)" }
        found.add("program", "Program", program)
        if let command, command.count > 1 { found.add("command", "Command", Commands.line(command)) }
        if let directory, host == nil { found.addRepository(around: directory) }
        found.add("tty", "Terminal", pane.tty)
        return found
    }

    /// What the tmux client on a terminal is showing.
    private static func tmux(_ tty: String) -> (session: String, directory: String, command: String)? {
        guard let path = ["/opt/homebrew/bin/tmux", "/usr/local/bin/tmux", "/usr/bin/tmux"].first(where: FileManager.default.isExecutableFile) else { return nil }
        let format = "#{session_name}:#{window_index}\t#{pane_current_path}\t#{pane_current_command}"
        guard let out = Run.output(path, ["display-message", "-p", "-c", "/dev/" + tty, format], within: 1) else { return nil }
        let parts = out.components(separatedBy: "\t")
        return parts.count == 3 ? (parts[0], parts[1], parts[2]) : nil
    }
}

/// Obsidian: the note, its vault and path, its own text, and a link that opens it again.
enum ObsidianInterpreter: Interpreter {
    static func reads(_ bundle: String) -> Bool { bundle == "md.obsidian" }

    static func interpret(_ window: AppWindow) -> Interpretation? {
        let support = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/obsidian/obsidian.json")
        let vaults = (try? Data(contentsOf: support)).map(Obsidian.vaults) ?? []
        guard let parsed = window.title.flatMap({ Obsidian.parse(title: $0, vaults: vaults.map(\.name)) }) else { return nil }
        var found = Interpretation()
        let vault = vaults.first { $0.name == parsed.vault }
        found.add("vault", "Vault", parsed.vault)
        guard let name = parsed.note else {
            found.title = parsed.vault
            found.reopen = Obsidian.link(vault: parsed.vault, file: "")
            return found
        }
        found.title = name
        // The vault is often in Documents, where the first look makes macOS ask. Don't hold the
        // note up for that: without an answer, the name is enough to open it again.
        let file = vault.flatMap { vault in Run.within(1.2) { locate(name, in: vault) } } ?? nil
        if let vault, let file {
            found.add("path", "Path", file)
            let full = URL(fileURLWithPath: vault.path).appendingPathComponent(file)
            found.add("file", "File", Paths.short(full.path))
            found.url = full.absoluteString
            found.text = Run.within(0.6) { try? String(contentsOf: full, encoding: .utf8) }.flatMap { $0.map { String($0.prefix(60_000)) } }
        }
        found.reopen = Obsidian.link(vault: parsed.vault, file: file ?? name)
        return found
    }

    /// Where in the vault the note in front is kept.
    private static func locate(_ note: String, in vault: Obsidian.Vault) -> String? {
        let root = URL(fileURLWithPath: vault.path)
        if let workspace = try? Data(contentsOf: root.appendingPathComponent(".obsidian/workspace.json")) {
            if let active = Obsidian.activeFile(workspace), Obsidian.matches(active, note: note) { return active }
            // Obsidian saves that file a moment after you switch notes.
            if let recent = Obsidian.recentFiles(workspace).first(where: { Obsidian.matches($0, note: note) }) { return recent }
        }
        guard let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else { return nil }
        var seen = 0
        for case let file as URL in files {
            seen += 1
            if seen > 20_000 { return nil }
            if file.pathExtension == "md", Obsidian.matches(file.path, note: note) { return String(file.path.dropFirst(root.path.count + 1)) }
        }
        return nil
    }
}

/// Code editors: the file, the line, the repository, and a link back to the line.
enum EditorInterpreter: Interpreter {
    static func reads(_ bundle: String) -> Bool { Editors.isEditor(bundle) }

    static func interpret(_ window: AppWindow) -> Interpretation? {
        guard let file = window.url.flatMap({ URL(string: $0) }), file.isFileURL else { return nil }
        var found = Interpretation()
        let line = window.labels().lazy.compactMap(Editors.line).first
        found.title = file.lastPathComponent + (line.map { ":\($0)" } ?? "")
        found.url = file.absoluteString
        found.add("file", "File", Paths.short(file.path))
        found.add("line", "Line", line.map(String.init))
        found.addRepository(around: file.deletingLastPathComponent().path)
        found.reopen = Editors.link(bundle: window.bundle, path: file.path, line: line)
        return found
    }
}

/// Finder: the folder in the window and what's selected in it.
enum FinderInterpreter: Interpreter {
    static func reads(_ bundle: String) -> Bool { bundle == "com.apple.finder" }

    static func interpret(_ window: AppWindow) -> Interpretation? {
        let script = """
        tell application id "com.apple.finder"
            set out to ""
            try
                set out to POSIX path of (target of front Finder window as alias)
            end try
            repeat with one in (get selection)
                try
                    set out to out & linefeed & POSIX path of (one as alias)
                end try
            end repeat
            return out
        end tell
        """
        guard let out = Run.output("/usr/bin/osascript", ["-e", script], within: 1.5) else { return nil }
        let lines = out.components(separatedBy: "\n")
        guard let folder = lines.first, !folder.isEmpty else { return nil }
        var found = Interpretation()
        let path = folder.count > 1 && folder.hasSuffix("/") ? String(folder.dropLast()) : folder
        found.title = Paths.short(path)
        found.url = URL(fileURLWithPath: path, isDirectory: true).absoluteString
        found.add("directory", "Folder", Paths.short(path))
        let selected = lines.dropFirst().filter { !$0.isEmpty }.prefix(12).map { Paths.short($0) }
        found.add("selected", "Selected", selected.joined(separator: "\n"))
        return found
    }
}

/// Slack and Discord: the channel or person, and the workspace.
enum ChatInterpreter: Interpreter {
    static func reads(_ bundle: String) -> Bool { ["com.tinyspeck.slackmacgap", "com.hnc.Discord"].contains(bundle) }

    static func interpret(_ window: AppWindow) -> Interpretation? {
        guard let title = window.title else { return nil }
        var found = Interpretation()
        if window.bundle == "com.hnc.Discord" {
            guard let chat = Chats.discord(title) else { return nil }
            found.title = chat.server.map { "\(chat.name) in \($0)" } ?? chat.name
            found.add("channel", "Channel", chat.name)
            found.add("workspace", "Server", chat.server)
        } else {
            guard let chat = Chats.slack(title) else { return nil }
            let name = chat.kind == "Channel" ? "#\(chat.name)" : chat.name
            found.title = chat.workspace.map { "\(name) in \($0)" } ?? name
            found.add("channel", chat.kind ?? "Conversation", name)
            found.add("workspace", "Workspace", chat.workspace)
        }
        return found
    }
}

/// A video in a browser: how far in, and a link to that moment.
enum VideoInterpreter: Interpreter {
    static func reads(_ bundle: String) -> Bool { Browsers.isBrowser(bundle) }

    static func interpret(_ window: AppWindow) -> Interpretation? {
        guard let url = window.url, let host = Page.host(of: url), ["youtube.com", "youtu.be"].contains(host), url.contains("v=") || host == "youtu.be",
              let position = window.values().lazy.compactMap(Videos.position).first else { return nil }
        var found = Interpretation()
        found.add("position", "At", "\(Videos.clock(position.at)) of \(Videos.clock(position.of))")
        found.reopen = Videos.link(url, at: position.at)
        return found
    }
}

/// Anything showing a file: which, and the page if it says.
enum DocumentInterpreter: Interpreter {
    static func reads(_ bundle: String) -> Bool { !Browsers.isBrowser(bundle) }

    static func interpret(_ window: AppWindow) -> Interpretation? {
        guard let file = window.url.flatMap({ URL(string: $0) }), file.isFileURL else { return nil }
        var found = Interpretation()
        found.title = file.lastPathComponent
        found.add("file", "File", Paths.short(file.path))
        if let page = ([window.title].compactMap { $0 } + window.labels()).lazy.compactMap({ Documents.page(in: $0) }).first {
            found.add("page", "Page", "\(page.page) of \(page.of)")
        }
        return found
    }
}

private final class Box<T> { var value: T? }

enum Run {
    /// A program's output, or nil if it failed or took too long.
    static func output(_ path: String, _ arguments: [String], within seconds: TimeInterval) -> String? {
        let process = Process(), out = Pipe()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.standardOutput = out
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        DispatchQueue.global().asyncAfter(deadline: .now() + seconds) { if process.isRunning { process.terminate() } }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .newlines)
        return process.terminationStatus == 0 && !text.isEmpty ? text : nil
    }

    /// Something that may block (macOS asking whether it may): nil if it hasn't finished in time.
    static func within<T>(_ seconds: TimeInterval, _ work: @escaping () -> T) -> T? {
        let box = Box<T>(), done = DispatchSemaphore(value: 0), lock = NSLock()
        DispatchQueue.global(qos: .userInitiated).async {
            let value = work()
            lock.withLock { box.value = value }
            done.signal()
        }
        guard done.wait(timeout: .now() + seconds) == .success else { return nil }
        return lock.withLock { box.value }
    }
}
