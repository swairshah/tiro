import Foundation
import Testing
@testable import TiroCore

@Suite struct TimelineTests {
    let article = NoteSource(kind: .web, app: "Google Chrome", url: "https://worksinprogress.co/issue/architect", title: "The greatest architect")
    let post = NoteSource(kind: .web, app: "Google Chrome", url: "https://x.com/someone/status/1", title: "(KV) Cache")

    @Test func eachStretchOnAPageIsOneSection() {
        let t0 = Date(timeIntervalSince1970: 1_795_600_000)
        let note = Note(
            text: "typed", createdAt: t0, source: article, quote: nil, images: ["screenshot.jpg", "clip-1.png", "screenshot-2.jpg"],
            pieces: [
                NotePiece(at: t0 + 10, source: NoteSource(kind: .web, url: "https://worksinprogress.co/issue/architect#dome", title: "The greatest architect"), quote: "a dome"),
                NotePiece(at: t0 + 20, source: article, images: ["clip-1.png"]),
                NotePiece(at: t0 + 30, source: article, said: "look at that ceiling"),
                NotePiece(at: t0 + 40, source: post, quote: "(KV) Cache Rules Everything Around Me", images: ["screenshot-2.jpg"]),
                NotePiece(at: t0 + 50, source: post, said: "cache reads are most of the cost"),
            ]
        )
        let sections = Timeline.of(note)
        #expect(sections.count == 2)
        #expect(sections[0].pageShots == ["screenshot.jpg"])
        #expect(sections[0].entries == [.quote("a dome"), .image("clip-1.png"), .said("look at that ceiling")])
        #expect(sections[1].pageShots == ["screenshot-2.jpg"])
        #expect(sections[1].entries == [.quote("(KV) Cache Rules Everything Around Me"), .said("cache reads are most of the cost")])
        #expect(note.said == ["look at that ceiling", "cache reads are most of the cost"])
        #expect(note.words == "typed\n\nlook at that ceiling\n\ncache reads are most of the cost")
    }

    @Test func theFileReadsInOrder() throws {
        let t0 = Date(timeIntervalSince1970: 1_795_600_000)
        let note = Note(createdAt: t0, source: article, images: ["screenshot.jpg", "clip-1.png"], pieces: [
            NotePiece(at: t0 + 5, source: article, images: ["clip-1.png"]),
            NotePiece(at: t0 + 9, source: article, said: "this one"),
        ])
        let file = NoteFile.render(note)
        let tail = try #require(file.components(separatedBy: NoteFile.marker).last)
        let order = ["The greatest architect", "![](screenshot.jpg)", "![](clip-1.png)", "this one"].map { tail.range(of: $0)?.lowerBound }
        #expect(order.allSatisfy { $0 != nil })
        #expect(zip(order, order.dropFirst()).allSatisfy { $0! < $1! })
        #expect(tail.components(separatedBy: "The greatest architect").count == 2)  // the page once
        #expect(try #require(NoteFile.parse(file)) == note)
    }

    @Test func spokenWordsAndHearsayFigures() {
        let text = """
        [Figure 1] Okay, so this is some cache stuff. [Figure 2] And the second.

        Figure 1: /Users/me/Library/Application Support/Hearsay/Figures/figure-1.png
        Figure 2: /tmp/figure-2.png
        """
        #expect(Spoken.parts(text) == [
            .figure("/Users/me/Library/Application Support/Hearsay/Figures/figure-1.png"),
            .words("Okay, so this is some cache stuff."),
            .figure("/tmp/figure-2.png"),
            .words("And the second."),
        ])
        #expect(Spoken.parts("just words") == [.words("just words")])
        #expect(Spoken.parts("[Figure 3] no path for it") == [.words("no path for it")])
    }

    @Test func respelledFiguresStillCome() {
        let text = """
        This is the first. [Figure:1] Then some more [figure 2] and the end.

        [Figure 1]: /tmp/one.png
        Figure: 2: `/tmp/two.png`
        [Figure 3](file:///tmp/three.png)
        Figure 4: /tmp/four.png
        """
        #expect(Spoken.parts(text) == [
            .words("This is the first."), .figure("/tmp/one.png"),
            .words("Then some more"), .figure("/tmp/two.png"),
            .words("and the end."),
            .figure("/tmp/three.png"), .figure("/tmp/four.png"),
        ])
    }

    @Test func aNoteOfOnlySpokenWordsHasAHeadline() {
        let note = Note(source: article, pieces: [NotePiece(source: article, said: "first thought\nmore")])
        #expect(note.headline == "first thought")
    }
}
