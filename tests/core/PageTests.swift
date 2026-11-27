import Foundation
import Testing
@testable import TiroCore

@Suite struct PageTests {
    @Test(arguments: [
        ("https://github.com/Rrrima/fairy-cursor", "GitHub", "Rrrima/fairy-cursor"),
        ("https://github.com/Rrrima/fairy-cursor/pull/13/files", "GitHub", "Rrrima/fairy-cursor PR #13"),
        ("https://github.com/a/b/blob/main/src/x.swift#L3", "GitHub", "a/b src/x.swift"),
        ("https://www.arxiv.org/pdf/1706.03762v7.pdf", "arXiv", "arXiv:1706.03762v7"),
        ("https://en.wikipedia.org/wiki/Tironian_notes", "Wikipedia", "Tironian notes"),
        ("https://news.ycombinator.com/item?id=42", "Hacker News", "item 42"),
        ("https://x.com/karpathy/status/1", "Twitter", "@karpathy"),
        ("https://old.reddit.com/r/macapps/", "Reddit", "r/macapps"),
        ("https://docs.google.com/spreadsheets/d/1", "Google Sheets", nil),
        ("https://m.youtube.com/watch?v=abc&t=3", "YouTube", "video abc"),
        ("https://blog.example.org/a.pdf", "blog.example.org", "a.pdf"),
        ("http://localhost:3000/x", "localhost", nil),
    ] as [(String, String, String?)])
    func facts(_ url: String, _ site: String, _ subject: String?) {
        let facts = Page.facts(url: url)
        #expect(facts.site == site)
        #expect(facts.subject == subject)
    }

    @Test(arguments: [
        ("Attention Is All You Need - Google Chrome - Swair", nil, "Attention Is All You Need"),
        ("(3) Home / X", "Twitter", "Home"),
        ("Diogo Almeida on X: \"(KV) Cache\" / X", "Twitter", "Diogo Almeida on Twitter: \"(KV) Cache\""),
        ("Tironian notes - Wikipedia — Zen Browser", "Wikipedia", "Tironian notes"),
        ("Rrrima/fairy-cursor: a cursor · GitHub", "GitHub", "Rrrima/fairy-cursor: a cursor"),
        ("Google Chrome - Wikipedia", "Wikipedia", "Google Chrome"),
        ("GitHub", "GitHub", "GitHub"),
        ("Arc lamps", nil, "Arc lamps"),
    ] as [(String, String?, String)])
    func titles(_ raw: String, _ site: String?, _ clean: String) {
        #expect(Page.cleanTitle(raw, site: site) == clean)
    }

    @Test func samePage() {
        #expect(Page.key("https://www.example.com/a/?utm_source=x&b=2#frag") == Page.key("http://example.com/a?b=2"))
        #expect(Page.key("https://example.com/a?id=1") != Page.key("https://example.com/a?id=2"))
        #expect(Page.key("file:///Users/me/My%20Paper.pdf") == "/Users/me/My Paper.pdf")
    }

    @Test func textFragments() {
        #expect(Page.link("https://a.b/c#old", to: "hello, big-world") == "https://a.b/c#:~:text=hello%2C%20big%2Dworld")
        #expect(Page.link("https://a.b", to: (1...20).map(String.init).joined(separator: " ")) == "https://a.b#:~:text=1%202%203%204%205,16%2017%2018%2019%2020")
        #expect(Page.link("https://a.b", to: nil) == "https://a.b")
        #expect(Page.link("file:///x.pdf", to: "hello") == "file:///x.pdf")
    }

    @Test func annotates() {
        var source = NoteSource(kind: .web, app: "Google Chrome", window: "Tironian notes - Wikipedia - Google Chrome", url: "https://en.wikipedia.org/wiki/Tironian_notes")
        Page.annotate(&source)
        #expect(source.title == "Tironian notes")
        #expect(source.place == "Wikipedia")
        #expect(source.host == "en.wikipedia.org")
    }

    @Test func passwordManagersAreLeftAlone() {
        #expect(Privacy.isSecretive(bundle: "com.1password.1password"))
        #expect(Privacy.isSecretive(bundle: "com.apple.Passwords"))
        #expect(!Privacy.isSecretive(bundle: "com.google.Chrome"))
        #expect(!Privacy.isSecretive(bundle: nil))
    }
}

@Suite struct SiteNameTests {
    @Test func theSiteNameComesOff() {
        #expect(Page.withoutSiteName("The greatest architect you’ve never heard of is in Pakistan - Works in Progress Magazine", url: "https://worksinprogress.co/issue/x/")
                == "The greatest architect you’ve never heard of is in Pakistan")
        #expect(Page.withoutSiteName("Attention Is All You Need | arXiv", url: "https://arxiv.org/abs/1706.03762") == "Attention Is All You Need")
        #expect(Page.withoutSiteName("Rust 2024 - Part 2", url: "https://blog.rust-lang.org/x") == "Rust 2024 - Part 2")
    }
}
