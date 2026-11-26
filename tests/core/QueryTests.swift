import Foundation
import Testing
@testable import TiroCore

@Suite struct QueryTests {
    let calendar: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "America/Los_Angeles")!; return c }()
    /// Wednesday 25 November 2026, 13:00 in Los Angeles.
    var now: Date { calendar.date(from: DateComponents(year: 2026, month: 11, day: 25, hour: 13))! }
    func day(_ m: Int, _ d: Int) -> Date { calendar.date(from: DateComponents(year: 2026, month: m, day: d))! }
    func parse(_ s: String) -> Query { Query(s, now: now, calendar: calendar) }

    @Test func words() {
        let q = parse(#"attention "scaled dot product" -softmax"#)
        #expect(q.terms == ["attention", "scaled dot product"])
        #expect(q.excluded == ["softmax"])
        #expect(q.match == #""attention"* AND "scaled dot product" NOT "softmax""#)
    }

    @Test func filters() {
        let q = parse("site:arxiv.org app:Chrome #Paper tag:ml has:quote has:screenshot")
        #expect(q.places == ["arxiv.org", "Chrome"])
        #expect(q.tags == ["paper", "ml"])
        #expect(q.has == [.quote, .image])
        #expect(q.terms.isEmpty)
        #expect(parse(#"site:"New York Times""#).places == ["New York Times"])
    }

    @Test func whatIsntAFilterIsAWord() {
        #expect(parse("std::vector http://a.b foo:bar on:someday").terms == ["std::vector", "http://a.b", "foo:bar", "on:someday"])
        #expect(parse(#""site:x""#).terms == ["site:x"])
    }

    @Test func dates() {
        #expect(parse("on:today").from == day(11, 25))
        #expect(parse("on:yesterday").until == day(11, 25))
        #expect(parse("on:2026-11").until == day(12, 1))
        #expect(parse("after:7d").from == day(11, 18))
        #expect(parse("before:2026-11-01").until == day(11, 1))
        #expect(parse("on:mon").from == day(11, 23))
        #expect(parse("on:wednesday").from == day(11, 25))
        #expect(parse("on:2026-02-30").terms == ["on:2026-02-30"])
        #expect(parse("on:13-13").from == nil)
    }

    @Test func emptiness() {
        #expect(parse("   ").isEmpty)
        #expect(parse("--- ...").match == nil)
    }
}
