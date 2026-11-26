import Foundation
import Testing
@testable import TiroCore

@Suite struct InterpretationTests {
    // MARK: Terminals

    @Test func secretsAreMasked() {
        func line(_ s: String...) -> String { Commands.line(s, home: "/Users/me") }
        #expect(line("/usr/bin/swift", "build", "-c", "release") == "swift build -c release")
        #expect(line("curl", "-H", "Authorization: Bearer abc123", "https://a.b") == "curl -H ••• https://a.b")
        #expect(line("deploy", "--token", "hunter2", "--verbose") == "deploy --token ••• --verbose")
        #expect(line("deploy", "--api-key=hunter2") == "deploy --api-key=•••")
        #expect(line("env", "OPENAI_API_KEY=sk-abcdefghijkl", "run") == "env OPENAI_API_KEY=••• run")
        #expect(line("x", "sk-proj-abcdefgh12345678") == "x •••")
        #expect(line("git", "clone", "https://me:pw@host/r") == "git clone https://•••@host/r")
        #expect(line("x", "0123456789abcdef0123456789abcdef") == "x •••")
        #expect(line("vim", "/Users/me/work/projects/very-long-directory-name-1234567890/file.swift") == "vim ~/work/projects/very-long-directory-name-1234567890/file.swift")
        #expect(line("echo", "two words") == "echo \"two words\"")
        #expect(line("x", String(repeating: "word ", count: 80)).count == 160)
    }

    @Test func programNames() {
        #expect(Commands.program(["/opt/homebrew/bin/nvim", "a"]) == "nvim")
        #expect(Commands.program(["-zsh"]) == "zsh")
        #expect(Commands.program(["node", "/x/node_modules/@scope/tool/dist/index.js"]) == "tool")
        #expect(Commands.program(["python3", "-u", "train.py"]) == "train")
        #expect(Commands.program(["node"]) == "node")
    }

    @Test func sshHosts() {
        #expect(Commands.sshHost(["ssh", "-p", "22", "me@box", "ls"]) == "me@box")
        #expect(Commands.sshHost(["/usr/bin/ssh", "-A", "box"]) == "box")
        #expect(Commands.sshHost(["vim", "ssh"]) == nil)
    }

    @Test func thePaneTheTitleNames() {
        let a = TerminalPane(tty: "ttys001", usedAt: Date(timeIntervalSince1970: 100), directory: "/Users/me/work/Tiro", command: ["claude"])
        let b = TerminalPane(tty: "ttys002", usedAt: Date(timeIntervalSince1970: 200), directory: "/Users/me/work/hearsay", command: ["nvim", "x"])
        let c = TerminalPane(tty: "ttys003", usedAt: Date(timeIntervalSince1970: 300), directory: "/Users/me")
        #expect(Terminals.front([a, b, c], title: "nvim x")?.tty == "ttys002")
        #expect(Terminals.front([a, b, c], title: "Tiro — zsh")?.tty == "ttys001")
        #expect(Terminals.front([a, b, c], title: nil)?.tty == "ttys003")          // typed in last
        #expect(Terminals.front([a, b, c], title: "something else")?.tty == "ttys003")
        #expect(Terminals.front([], title: "x") == nil)
        #expect(Terminals.isShell("-zsh") && Terminals.isShell("fish") && !Terminals.isShell("nvim"))
    }

    @Test func git() {
        #expect(Git.branch(head: "ref: refs/heads/feature/a-b\n") == "feature/a-b")
        #expect(Git.branch(head: "0123456789abcdef0123456789abcdef01234567\n") == "0123456")
        #expect(Git.branch(head: "") == nil)
        let config = "[core]\n\tbare = false\n[remote \"origin\"]\n\turl = git@github.com:Rrrima/fairy-cursor.git\n[remote \"x\"]\n\turl = nope"
        #expect(Git.remote(config: config) == "https://github.com/Rrrima/fairy-cursor")
        #expect(Git.web("https://user:token@github.com/a/b.git") == "https://github.com/a/b")
        #expect(Git.web("ssh://git@host.com/a/b") == "https://host.com/a/b")
        #expect(Git.remote(config: "") == nil)
    }

    @Test func paths() {
        #expect(Paths.short("/Users/me/work", home: "/Users/me") == "~/work")
        #expect(Paths.short("/Users/meow", home: "/Users/me") == "/Users/meow")
        #expect(Paths.isGuarded("/Users/me/Documents/Notes", home: "/Users/me"))
        #expect(!Paths.isGuarded("/Users/me/work", home: "/Users/me"))
    }

    // MARK: Obsidian

    @Test func obsidianTitles() throws {
        var found = try #require(Obsidian.parse(title: "Daily - 2026 - Notes - Obsidian v1.10.3"))
        #expect(found.note == "Daily - 2026" && found.vault == "Notes")
        found = try #require(Obsidian.parse(title: "Idea - My - Vault - Obsidian 1.12.1", vaults: ["My - Vault"]))
        #expect(found.note == "Idea" && found.vault == "My - Vault")
        found = try #require(Obsidian.parse(title: "Notes - Obsidian v1.10.3"))
        #expect(found.note == nil && found.vault == "Notes")
        #expect(Obsidian.parse(title: "Something else") == nil)
    }

    @Test func obsidianFiles() {
        let workspace = Data(#"{"main":{"children":[{"id":"x","state":{}},{"children":[{"id":"abc","type":"leaf","state":{"type":"markdown","state":{"file":"Ideas/Scribe.md","mode":"source"}}}]}]},"active":"abc","lastOpenFiles":["Ideas/Scribe.md","Old.md"]}"#.utf8)
        #expect(Obsidian.activeFile(workspace) == "Ideas/Scribe.md")
        #expect(Obsidian.recentFiles(workspace).last == "Old.md")
        #expect(Obsidian.activeFile(Data("{}".utf8)) == nil)
        #expect(Obsidian.matches("Ideas/Scribe.md", note: "Scribe") && !Obsidian.matches("Ideas/Scribe.md", note: "Other"))
        let vaults = Obsidian.vaults(Data(#"{"vaults":{"a":{"path":"/x/Old"},"b":{"path":"/x/Notes","open":true}}}"#.utf8))
        #expect(vaults.map(\.name) == ["Notes", "Old"])
        #expect(Obsidian.link(vault: "My Notes", file: "Ideas/C++ & more.md") == "obsidian://open?vault=My%20Notes&file=Ideas/C%2B%2B%20%26%20more")
    }

    // MARK: The rest

    @Test func editors() {
        #expect(Editors.line(in: "Ln 128, Col 4") == 128)
        #expect(Editors.line(in: "Line: 12  Col: 4") == 12)
        #expect(Editors.line(in: "Online 12") == nil)
        #expect(Editors.link(bundle: "com.microsoft.VSCode", path: "/a b/c.swift", line: 3) == "vscode://file/a%20b/c.swift:3")
        #expect(Editors.link(bundle: "com.apple.dt.Xcode", path: "/a", line: 3) == nil)
    }

    @Test func documentsAndVideos() throws {
        #expect(try #require(Documents.page(in: "Paper.pdf – Page 3 of 12")) == (3, 12))
        #expect(try #require(Documents.page(in: "3 of 12 pages")) == (3, 12))
        #expect(Documents.page(in: "Page 20 of 12") == nil)
        #expect(Documents.page(in: "2 of 5 stars") == nil)
        #expect(try #require(Videos.position("11 minutes 7 seconds of 48 minutes 38 seconds")) == (667, 2918))
        #expect(try #require(Videos.position("1 hour, 2 minutes, 3 seconds of 2 hours")) == (3723, 7200))
        #expect(Videos.position("50 percent") == nil)
        #expect(Videos.clock(667) == "11:07" && Videos.clock(3723) == "1:02:03")
        #expect(Videos.link("https://www.youtube.com/watch?v=a&t=3", at: 667) == "https://www.youtube.com/watch?v=a&t=667s")
        #expect(Videos.link("https://example.com/v", at: 1) == nil)
    }

    @Test func chats() throws {
        var slack = try #require(Chats.slack("general (Channel) - Acme - Slack"))
        #expect(slack == ("general", "Channel", "Acme"))
        slack = try #require(Chats.slack("! Jane Doe (DM) - Acme - 1 new item - Slack"))
        #expect(slack == ("Jane Doe", "DM", "Acme"))
        #expect(Chats.slack("Not it") == nil)
        #expect(try #require(Chats.discord("(3) #general | Server - Discord")) == ("#general", "Server"))
        #expect(try #require(Chats.discord("Discord | #a | B")) == ("#a", "B"))
        #expect(Chats.discord("Discord") == nil)
    }

    @Test func onlyLinksThatShowThings() {
        #expect(Reopen.isSafe("obsidian://open?vault=a") && Reopen.isSafe("file:///a"))
        #expect(!Reopen.isSafe("x-apple.systempreferences:com.apple.x") && !Reopen.isSafe("shortcuts://run-shortcut?name=x") && !Reopen.isSafe("nope"))
    }

    @Test func factsRoundTripAndAreFound() throws {
        var source = NoteSource(kind: .app, app: "Ghostty", bundle: "com.mitchellh.ghostty")
        var found = Interpretation()
        found.title = "~/work/Tiro"
        found.reopen = "obsidian://open?vault=a&file=b"
        found.add("directory", "Directory", "~/work/Tiro")
        found.add("branch", "Branch", "main: \"quoted\"")
        found.add("empty", "Empty", "  ")
        source.apply(found)
        let note = Note(text: "x", createdAt: Date(timeIntervalSince1970: 1_795_600_000), source: source)
        let back = try #require(NoteFile.parse(NoteFile.render(note)))
        #expect(back == note)
        #expect(back.source.fact("branch") == "main: \"quoted\"" && back.source.facts?.count == 2)

        let library = Library(root: FileManager.default.temporaryDirectory.appendingPathComponent("tiro-tests-\(UUID().uuidString)", isDirectory: true))
        try library.write(note)
        let index = try Index(library: library)
        try index.sync()
        #expect(try index.search(Query("quoted")).count == 1)
    }
}
