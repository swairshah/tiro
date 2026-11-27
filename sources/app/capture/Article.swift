import AppKit
import TiroCore
import WebKit

/// The article on a page, as a reader shows it: Mozilla's Readability (Firefox's Reader View) run
/// on the page as the browser rendered it, when the browser lets Tiro ask, or as the site serves it.
struct Article: Sendable {
    var url: String
    var title: String?
    var byline: String?
    var siteName: String?
    var published: String?
    /// Cleaned up, with links and pictures pointing back at the site.
    var html: String
    var text: String

    /// Kept on its own in page.html: a heading, then the article.
    var page: String {
        func escape(_ s: String) -> String {
            s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: "\"", with: "&quot;")
        }
        let date = published.flatMap { (try? Date($0, strategy: .iso8601))?.formatted(date: .long, time: .omitted) ?? String($0.prefix(10)) }
        let byline = [self.byline, date].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.joined(separator: " · ")
        var head = ""
        if let siteName { head += "<p class=\"site\">\(escape(siteName))</p>" }
        if let title { head += "<h1><a href=\"\(escape(url))\">\(escape(title))</a></h1>" }
        if !byline.isEmpty { head += "<p class=\"byline\">\(escape(byline))</p>" }
        return "<article data-url=\"\(escape(url))\"><header>\(head)</header>\(html)</article>"
    }
}

@MainActor
enum Articles {
    /// nil when the page isn't much of an article (a feed, an app, a sign-in wall).
    /// In order of what's best: the page as the browser has it (when it lets Tiro ask), as the site
    /// serves it (unless it only shows anything signed in), as the window shows it to Accessibility.
    static func read(url: String, bundle: String?, askBrowser: Bool, window: WindowInfo? = nil) async -> Article? {
        guard let page = URL(string: url), ["http", "https"].contains(page.scheme) else { return nil }
        if askBrowser, let bundle, Browsers.isBrowser(bundle), let html = await Task.detached(operation: { BrowserScript.html(bundle) }).value,
           let article = await parse(html, url: url) { return article }
        if !Self.signedIn.contains(where: { page.host?.hasSuffix($0) == true }), let html = await fetch(page), let article = await parse(html, url: url) {
            return article
        }
        if let window, let html = await ContextReader.pageHTML(window) { return await parse(html, url: url) }
        return nil
    }

    private static func parse(_ html: String, url: String) async -> Article? {
        // Something to read: a few real paragraphs, not a feed of titles.
        guard let article = await Parser.shared.parse(html, url: url) else { return nil }
        let paragraphs = article.text.components(separatedBy: "\n\n").filter { $0.count >= 80 }.count
        return paragraphs >= 3 || article.text.count >= 3000 ? article : nil
    }

    /// page.html, one article per page, by `Page.key` of its address.
    nonisolated static func byPage(_ html: String) -> [String: String] {
        let mark = "<article data-url=\""
        var out: [String: String] = [:]
        for part in html.components(separatedBy: mark).dropFirst() {
            guard let end = part.firstIndex(of: "\"") else { continue }
            let url = String(part[..<end]).replacingOccurrences(of: "&quot;", with: "\"").replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&amp;", with: "&")
            out[Page.key(url)] = mark + part
        }
        return out
    }

    private static let signedIn = ["x.com", "twitter.com", "facebook.com", "instagram.com", "linkedin.com", "threads.net", "reddit.com"]

    /// As the site serves it to anyone: no cookies, so no sign-in.
    private static func fetch(_ url: URL) async -> String? {
        var request = URLRequest(url: url, timeoutInterval: 12)
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15", forHTTPHeaderField: "User-Agent")
        request.setValue("text/html", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await URLSession(configuration: .ephemeral).data(for: request),
              let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              http.mimeType?.contains("html") == true, data.count < 8_000_000 else { return nil }
        return String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
    }

    /// A page of its own that's never shown, with Readability in it. The page being read is only
    /// parsed there, never run: its scripts don't execute and nothing it links to loads.
    private final class Parser: NSObject, WKNavigationDelegate {
        static let shared = Parser()
        private var web: WKWebView?
        private var ready: [CheckedContinuation<Void, Never>] = []
        private var loaded = false

        func parse(_ html: String, url: String) async -> Article? {
            await prepare()
            guard let web else { return nil }
            let body = """
            const doc = new DOMParser().parseFromString(html, "text/html");
            const base = doc.createElement("base");
            base.href = url;
            doc.head.prepend(base);
            const found = new Readability(doc, { charThreshold: 400 }).parse();
            if (!found) return null;
            // Its text a block at a time, so paragraphs stay apart.
            const blocks = [], kinds = "p,h1,h2,h3,h4,h5,h6,li,blockquote,pre,figcaption,td,div";
            const body = new DOMParser().parseFromString(found.content, "text/html").body;
            for (const e of body.querySelectorAll(kinds)) {
                if (e.querySelector(kinds)) continue;
                const t = e.textContent.replace(/\\s+/g, " ").trim();
                if (t) blocks.push(t);
            }
            return { title: found.title, byline: found.byline, siteName: found.siteName, published: found.publishedTime,
                     html: found.content, text: blocks.join("\\n\\n") || found.textContent };
            """
            guard let result = try? await web.callAsyncJavaScript(body, arguments: ["html": html, "url": url], contentWorld: .defaultClient),
                  let found = result as? [String: Any], let content = found["html"] as? String else { return nil }
            func field(_ key: String) -> String? { (found[key] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfBlank }
            let text = found["text"] as? String ?? ""
            return Article(url: url, title: field("title").map { title in field("siteName").map { Page.cleanTitle(title, site: $0) } ?? Page.withoutSiteName(title, url: url) }, byline: field("byline"), siteName: field("siteName"),
                           published: field("published"), html: content, text: text)
        }

        private func prepare() async {
            if loaded { return }
            if web == nil {
                guard let source = Self.readability else { return }
                let config = WKWebViewConfiguration()
                config.userContentController.addUserScript(WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .defaultClient))
                let web = WKWebView(frame: .zero, configuration: config)
                web.navigationDelegate = self
                self.web = web
                web.loadHTMLString("<!doctype html><title>tiro</title>", baseURL: nil)
            }
            await withCheckedContinuation { ready.append($0) }
        }

        nonisolated func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            MainActor.assumeIsolated {
                loaded = true
                ready.forEach { $0.resume() }
                ready = []
            }
        }

        private static var readability: String? {
            let bundled = Bundle.main.url(forResource: "Readability", withExtension: "js")
            // Run from the build folder, it's next to the sources.
            let here = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../resources/js/Readability.js").standardized
            return [bundled, here].compactMap { $0 }.lazy.compactMap { try? String(contentsOf: $0, encoding: .utf8) }.first
        }
    }
}

private extension String {
    var nilIfBlank: String? { isEmpty ? nil : self }
}
