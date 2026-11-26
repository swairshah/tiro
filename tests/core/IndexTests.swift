import Foundation
import Testing
@testable import TiroCore

@Suite struct IndexTests {
    let library: Library

    init() {
        library = Library(root: FileManager.default.temporaryDirectory.appendingPathComponent("tiro-tests-\(UUID().uuidString)", isDirectory: true))
    }

    @discardableResult
    func add(_ text: String, url: String? = nil, app: String = "Google Chrome", quote: String? = nil, ago days: Double = 0, page: String? = nil) throws -> Note {
        var source = url == nil ? NoteSource(kind: .app, app: app, bundle: "com.test.\(app)") : NoteSource(kind: .web, app: app, url: url)
        Page.annotate(&source)
        let note = Note(text: text, createdAt: Date(timeIntervalSinceNow: -days * 86_400), source: source, quote: quote)
        try library.write(note)
        if let page { try library.attach(Data(page.utf8), named: NoteFile.pageText, to: note) }
        return note
    }

    @Test func findsWordsWherever() throws {
        let a = try add("residual connections matter", url: "https://arxiv.org/abs/1", quote: "we employ layer normalization", page: "Softmax is used for probabilities")
        try add("groceries", app: "Notes")
        let index = try Index(library: library)
        #expect(try index.sync())
        #expect(try index.sync() == false)

        func find(_ s: String) throws -> Hit? { try index.search(Query(s)).first }
        #expect(try find("connection")?.note.id == a.id)                    // stems
        #expect(try find("resid")?.field == .note)                    // prefixes
        #expect(try find("normalization")?.field == .quote)
        let hit = try #require(try find("softmax"))
        #expect(hit.field == .page)
        #expect(hit.snippet?.runs.first == Snippet.Run(text: "Softmax", matched: true))
        #expect(try find("arxiv")?.field == .title)
        #expect(try find("org")?.field == .place)
        #expect(try find("sidual")?.note.id == a.id)                        // middles, when nothing starts so
        #expect(try find("residual -connections") == nil)
        #expect(try find("residual groceries") == nil)
    }

    @Test func whatYouWroteRanksAboveWhatYouRead() throws {
        try add("unrelated", url: "https://a.com", page: String(repeating: "tokenizer ", count: 50))
        let mine = try add("the tokenizer is the bug", url: "https://b.com", ago: 3)
        let index = try Index(library: library)
        try index.sync()
        #expect(try index.search(Query("tokenizer")).map(\.note.id).first == mine.id)
    }

    @Test func filters() throws {
        let a = try add("one #paper", url: "https://arxiv.org/abs/1?utm_source=x")
        let b = try add("two", app: "Xcode", ago: 2)
        let index = try Index(library: library)
        try index.sync()
        func ids(_ s: String) throws -> [String] { try index.search(Query(s)).map(\.note.id) }
        #expect(try ids("") == [a.id, b.id])
        #expect(try ids("site:arxiv") == [a.id])
        #expect(try ids("app:xcode") == [b.id])
        #expect(try ids("in:web:arxiv.org") == [a.id])
        #expect(try ids("#paper") == [a.id])
        #expect(try ids("#pap") == [])
        #expect(try ids("on:today") == [a.id])
        #expect(try ids("before:today") == [b.id])
        #expect(try ids("page:http://www.arxiv.org/abs/1#s2") == [a.id])
        #expect(try ids("has:quote") == [])
        #expect(try index.places().map(\.name).sorted() == ["Xcode", "arXiv"])
        #expect(try index.tags().map(\.tag) == ["paper"])
        #expect(try index.days().values.reduce(0, +) == 2)
    }

    @Test func aNoteGatheredFromTwoPagesIsFoundByBoth() throws {
        var note = try add("compare these", url: "https://arxiv.org/abs/1", quote: "first")
        var other = NoteSource(kind: .web, url: "https://github.com/a/b/issues/7")
        Page.annotate(&other)
        note.pieces = [NotePiece(source: other, quote: "zebra crossing")]
        try library.write(note)
        let index = try Index(library: library)
        try index.sync()
        func ids(_ s: String) throws -> [String] { try index.search(Query(s)).map(\.note.id) }
        for query in ["site:arxiv.org", "site:github.com", "in:web:github.com", "page:https://github.com/a/b/issues/7", "zebra", "has:quote"] {
            #expect(try ids(query) == [note.id], "\(query)")
        }
        #expect(try index.places().map(\.name).sorted() == ["GitHub", "arXiv"])
        #expect(try index.places().allSatisfy { $0.count == 1 })
    }

    @Test func followsTheFiles() throws {
        var note = try add("first words", url: "https://a.com")
        let index = try Index(library: library)
        try index.sync()
        note.text = "second thoughts entirely"
        try library.write(note)
        try index.sync()
        #expect(try index.search(Query("first")).isEmpty)
        #expect(try index.search(Query("thoughts")).count == 1)
        try FileManager.default.removeItem(at: library.folder(for: note))
        try index.sync()
        #expect(try index.count() == 0)
        #expect(try index.search(Query("thoughts")).isEmpty)
    }

    @Test func sameLibraryOpenTwice() throws {
        let app = try Index(library: library), cli = try Index(library: library)
        let note = try add("shared")
        try cli.sync()
        #expect(try app.search(Query("shared")).first?.note.id == note.id)
        #expect(try app.notes(idPrefix: String(note.id.prefix(4))).map(\.id) == [note.id])
        #expect(try app.notes(idPrefix: "%") == [])
    }

    @Test func survivesADamagedIndex() throws {
        try add("still here")
        try FileManager.default.createDirectory(at: library.indexURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("not a database, not at all, but long enough to look like something".utf8).write(to: library.indexURL)
        let index = try Index(library: library)
        try index.sync()
        #expect(try index.count() == 1)
    }

    @Test func oddSearchesDontBreakIt() throws {
        try add("a \"quoted\" thing -- and c++ 100%")
        let index = try Index(library: library)
        try index.sync()
        for s in ["\"", "''", "AND", "a OR b", "NEAR(", "*", "c++", "100%", "--", "col:on", "(", "-", "#", "-a"] {
            #expect(throws: Never.self) { try index.search(Query(s)) }
        }
        #expect(try index.search(Query("c++")).count == 1)
        #expect(try index.search(Query("\"quoted thing\"")).count == 1)
    }

    @Test func notesStayInTheirFolderAndComeBackFromTheTrash() throws {
        let note = try add("keep me")
        let folder = library.folder(for: note)
        #expect(folder.lastPathComponent.hasSuffix(note.id))
        #expect(library.folder(for: note) == folder)
        let trashed = try #require(try library.trash(note))
        #expect(!FileManager.default.fileExists(atPath: folder.path))
        try library.restore(note, from: trashed)
        #expect(library.read(folder)?.text == "keep me")
    }
}
