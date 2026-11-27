import AppKit
import SwiftUI
import WebKit

/// The article a note was taken on (page.html), set for reading. As tall as the article: the
/// note around it scrolls, not the article on its own. Links open in the browser.
struct ReaderView: NSViewRepresentable {
    let html: String
    /// Text size, from Settings.
    var zoom: CGFloat = 1
    /// The page's name and site, when nothing around it says them already.
    var showsTitle = true
    @Binding var height: CGFloat

    func makeCoordinator() -> Coordinator { Coordinator(height: $height) }

    func makeNSView(context: Context) -> PassingWebView {
        let config = WKWebViewConfiguration()
        config.userContentController.add(WeakHandler(context.coordinator), name: "height")
        config.userContentController.addUserScript(WKUserScript(source: Self.measure, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        let web = PassingWebView(frame: .zero, configuration: config)
        web.navigationDelegate = context.coordinator
        web.setValue(false, forKey: "drawsBackground")
        web.pageZoom = zoom
        web.loadHTMLString(Self.document(html, showsTitle: showsTitle), baseURL: URL(string: "https://tiro.invalid/"))
        context.coordinator.shown = html
        return web
    }

    func updateNSView(_ web: PassingWebView, context: Context) {
        if web.pageZoom != zoom { web.pageZoom = zoom }
        guard context.coordinator.shown != html else { return }
        context.coordinator.shown = html
        web.loadHTMLString(Self.document(html, showsTitle: showsTitle), baseURL: URL(string: "https://tiro.invalid/"))
    }

    static func dismantleNSView(_ web: PassingWebView, coordinator: Coordinator) {
        web.configuration.userContentController.removeScriptMessageHandler(forName: "height")
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var height: Binding<CGFloat>
        var shown = ""

        init(height: Binding<CGFloat>) { self.height = height }

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let value = message.body as? Double, abs(CGFloat(value) - height.wrappedValue) > 1 else { return }
            height.wrappedValue = CGFloat(value)
        }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
            if action.navigationType == .linkActivated, let url = action.request.url {
                NSWorkspace.shared.open(url)
                return decisionHandler(.cancel)
            }
            decisionHandler(.allow)
        }
    }

    /// The scroll wheel belongs to the note around it.
    final class PassingWebView: WKWebView {
        override func scrollWheel(with event: NSEvent) { nextResponder?.scrollWheel(with: event) }
    }

    /// The page keeps no hold on what's showing it.
    private final class WeakHandler: NSObject, WKScriptMessageHandler {
        weak var target: WKScriptMessageHandler?
        init(_ target: WKScriptMessageHandler) { self.target = target }
        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            target?.userContentController(controller, didReceive: message)
        }
    }

    private static let measure = """
    (() => {
      const post = () => webkit.messageHandlers.height.postMessage(Math.ceil(document.documentElement.scrollHeight));
      new ResizeObserver(post).observe(document.body);
      window.addEventListener("load", post);
      post();
    })();
    """

    static func document(_ html: String, showsTitle: Bool = true) -> String {
        """
        <!doctype html><html><head><meta charset="utf-8"><style>
        :root { color-scheme: light dark; --ink: #23262d; --soft: #858a94; --rule: rgba(127,127,127,.24); --tint: rgba(127,127,127,.09); --link: #3456c4; }
        @media (prefers-color-scheme: dark) { :root { --ink: #e4e5e9; --soft: #9a9ea8; --link: #9db2ff; } }
        html, body { margin: 0; padding: 0; background: transparent; overflow: hidden; }
        body { font: 15.5px/1.68 ui-serif, "New York", Georgia, serif; color: var(--ink); -webkit-font-smoothing: antialiased; word-wrap: break-word; }
        article + article { margin-top: 40px; padding-top: 28px; border-top: 1px solid var(--rule); }
        header .site { font: 600 11px/1.3 -apple-system, system-ui; letter-spacing: .07em; text-transform: uppercase; color: var(--soft); margin: 0 0 6px; }
        h1 { font: 700 22px/1.26 ui-serif, Georgia, serif; letter-spacing: -.01em; margin: 0 0 6px; }
        h1 a { color: inherit; }
        .byline { font: 13px/1.4 -apple-system, system-ui; color: var(--soft); margin: 0 0 24px; }
        h2, h3, h4, h5 { font-family: ui-serif, Georgia, serif; line-height: 1.3; margin: 1.7em 0 .5em; }
        h2 { font-size: 19px; } h3 { font-size: 17px; } h4, h5 { font-size: 15.5px; }
        p, ul, ol { margin: 0 0 1em; }
        li { margin: .25em 0; }
        img, video, picture { max-width: 100%; height: auto; display: block; border-radius: 6px; }
        img { margin: 1.3em 0 .5em; }
        figure { margin: 1.5em 0; }
        figure img { margin: 0 0 .5em; }
        figcaption { font: 12.5px/1.5 -apple-system, system-ui; color: var(--soft); }
        blockquote { margin: 1.3em 0; padding: 0 0 0 16px; border-left: 3px solid var(--rule); font-style: italic; }
        pre { background: var(--tint); padding: 12px 14px; border-radius: 8px; overflow-x: auto; font: 12.5px/1.5 ui-monospace, Menlo, monospace; }
        code { font: .86em ui-monospace, Menlo, monospace; background: var(--tint); padding: 1px 4px; border-radius: 4px; }
        pre code { background: none; padding: 0; }
        a { color: var(--link); text-decoration: none; }
        a:hover { text-decoration: underline; }
        table { border-collapse: collapse; font-size: 13px; margin: 1em 0; display: block; overflow-x: auto; }
        td, th { border: 1px solid var(--rule); padding: 4px 8px; }
        hr { border: 0; border-top: 1px solid var(--rule); margin: 2em 0; }
        [style] { position: static !important; transform: none !important; }
        \(showsTitle ? "" : "article > header .site, article > header h1 { display: none; } .byline { margin-bottom: 14px; }")
        </style></head><body>\(html)</body></html>
        """
    }
}

/// One page's article in a note, where the page comes in it: a few paragraphs, then all of it
/// when asked. Its title is already above it.
struct PageReader: View {
    let html: String
    var scale: CGFloat = 1
    private let fold: CGFloat = 240
    @State private var height: CGFloat = 120
    @State private var open = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ReaderView(html: html, zoom: scale, showsTitle: false, height: $height)
                .frame(height: open ? height : min(height, fold))
                .clipped()
                .overlay(alignment: .bottom) {
                    if !open && height > fold {
                        LinearGradient(colors: [Ink.card.opacity(0), Ink.card], startPoint: .top, endPoint: .bottom)
                            .frame(height: 80)
                            .allowsHitTesting(false)
                    }
                }
            if height > fold {
                QuietButton(title: open ? "Show less" : "Read the whole page", symbol: open ? "chevron.up" : "chevron.down") {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.9)) { open.toggle() }
                }
            }
        }
    }
}
