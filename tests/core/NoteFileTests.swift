import Foundation
import Testing
@testable import TiroCore

@Suite struct NoteFileTests {
    let full = Note(
        id: "k7h2mx9p", text: "# Heading\n\nthe *point* is #attention\n", createdAt: Date(timeIntervalSince1970: 1_795_600_000.125),
        source: NoteSource(kind: .web, app: "Google Chrome", bundle: "com.google.Chrome", window: "A: \"quoted\" title", url: "https://arxiv.org/abs/1706.03762",
                           title: "Attention [v7]", site: "arXiv", subject: "arXiv:1706.03762", author: "Vaswani", published: "2017", summary: "two\nlines"),
        quote: "first line\n---\nthird: line", extraTags: ["paper"], images: ["screenshot.jpg", "clip-1.png"])

    @Test func roundTrips() throws {
        let back = try #require(NoteFile.parse(NoteFile.render(full)))
        #expect(back == full)
    }

    @Test func piecesRoundTrip() throws {
        var note = full
        note.images.append("clip-2.png")
        note.pieces = [
            NotePiece(at: Date(timeIntervalSince1970: 1_795_600_100), source: NoteSource(kind: .web, url: "https://a.b/c", title: "Other: \"page\""), quote: "two\nlines"),
            NotePiece(at: Date(timeIntervalSince1970: 1_795_600_200), source: NoteSource(kind: .app, app: "Preview"), images: ["clip-2.png"]),
        ]
        let file = NoteFile.render(note)
        #expect(try #require(NoteFile.parse(file)) == note)
        #expect(file.components(separatedBy: "![](clip-2.png)").count == 2)     // pictured once
        #expect(note.quotes == ["first line\n---\nthird: line", "two\nlines"])
    }

    @Test(arguments: ["", "one line", "ends with newline\n", "\nstarts with one", "has\n\n---\n\na rule", "two\n\n\n"])
    func bodyRoundTrips(_ text: String) throws {
        var note = full
        note.text = text
        #expect(try #require(NoteFile.parse(NoteFile.render(note))).text == text)
        note.quote = nil; note.images = []; note.source = .manual
        #expect(try #require(NoteFile.parse(NoteFile.render(note))).text == text)
    }

    @Test func readsAHandEditedFile() throws {
        let note = try #require(NoteFile.parse("---\r\nid: abc\r\ncreated: 2026-11-25T10:00:00Z\r\ntags: [one, two]\r\nsite: Plain words\r\n---\r\n\r\nhello"))
        #expect(note.text == "hello")
        #expect(note.extraTags == ["one", "two"])
        #expect(note.source.site == "Plain words")
    }

    @Test func ignoresOtherMarkdown() {
        #expect(NoteFile.parse("# Just a file") == nil)
        #expect(NoteFile.parse("---\ntitle: no id\n---\nx") == nil)
        #expect(NoteFile.parse("---\nid: unterminated") == nil)
    }

    @Test func tags() {
        #expect(Tags.inText("#Paper on #deep-learning, see example.com/a#frag and &#39; but not # heading or #1") == ["paper", "deep-learning"])
        #expect(full.tags == ["attention", "paper"])
    }

    @Test func headlines() {
        #expect(full.headline == "Heading")
        var note = full
        note.text = "- [ ] **do** [this](http://x.y)"
        #expect(note.headline == "do this")
        note.text = "  "
        #expect(note.headline == "“first line”")
        note.quote = nil
        #expect(note.headline == "Attention [v7]")
    }
}
