import Foundation
import Testing
@testable import TiroCore

@Suite struct GatheringTests {
    struct Thing: Identifiable, Equatable { let id: String }

    @Test func escapeTakesBackOnlyTheLastThing() {
        var g = Gathering<Thing>()
        g.add(Thing(id: "page"))
        g.type("h"); g.type("hi")
        g.add(Thing(id: "quote"))
        g.type("hi there")
        guard case .text = g.takeBack() else { Issue.record("text first"); return }
        #expect(g.text == "hi")
        guard case .item(let item) = g.takeBack() else { Issue.record("then the quote"); return }
        #expect(item.id == "quote")
        #expect(g.items.map(\.id) == ["page"])
        guard case .text = g.takeBack() else { Issue.record("then the words"); return }
        #expect(g.text == "")
        #expect(!g.isEmpty)
        _ = g.takeBack()
        #expect(g.isEmpty)
        #expect(g.takeBack() == nil)
    }

    @Test func aRunOfTypingIsOneThingUntilAPause() {
        var g = Gathering<Thing>()
        g.add(Thing(id: "page"))
        for end in ["a", "ab", "abc"] { g.type(end) }
        g.pause()
        g.type("abcd")
        _ = g.takeBack()
        #expect(g.text == "abc")
        _ = g.takeBack()
        #expect(g.text == "")
    }

    @Test func whatWasUndoneByHandIsSkipped() {
        var g = Gathering<Thing>()
        g.add(Thing(id: "page"))
        g.add(Thing(id: "clip"))
        g.type("x"); g.type("")
        g.remove("clip")
        guard case .item(let item) = g.takeBack() else { Issue.record("expected the page"); return }
        #expect(item.id == "page")
    }

    @Test func putBack() {
        var g = Gathering<Thing>()
        g.add(Thing(id: "page"))
        g.type("words")
        _ = g.takeBack()
        #expect(g.canPutBack)
        _ = g.putBack()
        #expect(g.text == "words")
        #expect(!g.canPutBack)
        _ = g.takeBack()
        g.add(Thing(id: "clip"))
        #expect(!g.canPutBack)      // something else happened since
        _ = g.takeBack()
        _ = g.putBack()
        #expect(g.items.map(\.id) == ["page", "clip"])
    }
}

extension Gathering.TookBack: Equatable where Item: Equatable {
    public static func == (a: Self, b: Self) -> Bool {
        switch (a, b) {
        case (.text, .text): return true
        case let (.item(x), .item(y)): return x == y
        default: return false
        }
    }
}

@Suite struct ShakeTests {
    func feed(_ d: ShakeDetector, hz: Double, amplitude: Double, seconds: Double, angle: Double = 0) -> Int {
        (0...Int(seconds * 120)).reduce(0) { fired, i in
            let t = Double(i) / 120, s = amplitude * sin(2 * .pi * hz * t)
            return fired + (d.feed(x: 800 + s * cos(angle), y: 500 + s * sin(angle), at: t) ? 1 : 0)
        }
    }

    @Test(arguments: [0.0, 0.8, 1.57]) func aShakeIsAShakeInAnyDirection(_ angle: Double) {
        #expect(feed(ShakeDetector(), hz: 4, amplitude: 60, seconds: 1, angle: angle) == 1)
    }

    @Test func aFewStrokesArent() { #expect(feed(ShakeDetector(), hz: 4, amplitude: 60, seconds: 0.5) == 0) }
    @Test func trembleIsnt() { #expect(feed(ShakeDetector(), hz: 6, amplitude: 6, seconds: 3) == 0) }
    @Test func slowSweepingIsnt() { #expect(feed(ShakeDetector(), hz: 0.7, amplitude: 120, seconds: 5) == 0) }

    @Test func circlingIsnt() {
        let d = ShakeDetector()
        #expect((0...600).allSatisfy { i in
            let a = 2 * .pi * 2 * Double(i) / 120
            return !d.feed(x: 800 + 80 * cos(a), y: 500 + 80 * sin(a), at: Double(i) / 120)
        })
    }
}
