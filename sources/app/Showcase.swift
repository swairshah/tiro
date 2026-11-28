import AppKit
import SwiftUI
import TiroCore
import WebKit

/// The README's pictures: TIRO_DEMO=showcase with an empty TIRO_HOME and TIRO_OUT. Builds a small
/// library from public pages and draws Tiro's views off screen, web pages included.
@MainActor
struct Showcase {
    let keeper: Keeper
    let model: LibraryModel
    let out: URL

    func run() async {
        let today = Calendar.current.startOfDay(for: Date())
        func at(_ hour: Int, _ minute: Int) -> Date { today.addingTimeInterval(Double(hour * 3600 + minute * 60)) }

        // Tiro's namesake: a highlight, the manuscript, and something said about it.
        let wiki = NoteSource(kind: .web, app: "Google Chrome", bundle: "com.google.Chrome", url: "https://en.wikipedia.org/wiki/Tironian_notes",
                              title: "Tironian notes", site: "Wikipedia", subject: "Tironian notes")
        let tironian = Note(
            text: "the original note-taker #history", createdAt: at(9, 14), source: wiki,
            quote: "Tironian notes are a form of thousands of signs that were formerly used in a system of shorthand dating from the 1st century BCE",
            images: ["clip-1.png"],
            pieces: [
                NotePiece(at: at(9, 15), source: wiki, images: ["clip-1.png"]),
                NotePiece(at: at(9, 16), source: wiki, said: "So this is where the name comes from. Tiro wrote fast enough to keep up with Cicero, which is the whole idea."),
            ])
        await save(tironian, pictures: ["clip-1.png": "https://upload.wikimedia.org/wikipedia/commons/5/5e/Laon_444_275v.png"])

        let arxiv = NoteSource(kind: .web, app: "Google Chrome", bundle: "com.google.Chrome", url: "https://arxiv.org/abs/1706.03762",
                               title: "Attention Is All You Need", site: "arXiv", subject: "arXiv:1706.03762", author: "Ashish Vaswani et al.")
        await save(Note(text: "why scale by √dₖ? the variance argument in the footnote. try it on the toy model #paper", createdAt: at(10, 32), source: arxiv,
                        quote: "The dominant sequence transduction models are based on complex recurrent or convolutional neural networks"))

        let essay = NoteSource(kind: .web, app: "Safari", bundle: "com.apple.Safari", url: "https://paulgraham.com/greatwork.html",
                               title: "How to Do Great Work", site: "paulgraham.com", author: "Paul Graham")
        await save(Note(createdAt: at(11, 48), source: essay, quote: "The way to figure out what to work on is by working.",
                        pieces: [NotePiece(at: at(11, 49), source: essay, said: "Keep coming back to this one. Write it on the wall.")]))

        let terminal = NoteSource(kind: .app, app: "Ghostty", bundle: "com.mitchellh.ghostty", window: "swift build — tiro", title: "swift build",
                                  facts: [Fact("directory", "Folder", "~/work/projects/tiro"), Fact("branch", "Branch", "main"), Fact("program", "Running", "swift build")])
        await save(Note(text: "the release build needs the 26 SDK without Xcode:\n\n```bash\nSDKROOT=$(xcrun --show-sdk-path) swift build -c release\n```\n#tiro",
                        createdAt: at(14, 5), source: terminal))

        let readability = NoteSource(kind: .web, app: "Google Chrome", bundle: "com.google.Chrome", url: "https://github.com/mozilla/readability",
                                     title: "mozilla/readability: A standalone version of the readability lib", site: "GitHub", subject: "mozilla/readability")
        await save(Note(text: "this is what Firefox's Reader View runs. use it for the page under each note", createdAt: at(16, 20), source: readability,
                        quote: "A standalone version of the readability library used for Firefox Reader View."))

        try? await Task.sleep(for: .seconds(1.5))

        // The note, as it reads in the library.
        guard let note = keeper.note(tironian.id) else { return print("no note") }
        await preload(note)
        await draw(Framed(size: CGSize(width: 600, height: 1080), lights: false) { DetailView(note: note, model: model).padding(12).background(Ink.page) },
                   CGSize(width: 720, height: 1200), "note.png")

        // A day of notes, with that one open.
        model.go(to: today)
        model.show(note)
        await draw(Framed(size: CGSize(width: 1440, height: 880)) { LibraryView(model: model, openSettings: {}) }, CGSize(width: 1560, height: 1000), "library.png")

        // Taking it: the line by the page, the picture already in it.
        let draft = Draft(keeper: keeper)
        draft.pickUp(wiki, quote: tironian.quote)
        if let image = NSImage(contentsOf: keeper.library.folder(for: note).appendingPathComponent("clip-1.png"))?.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            draft.paste(image)
        }
        draft.text = "the original note-taker #history"
        let stage = ComposerView.Stage()
        stage.open = true
        stage.showsDetails = true
        let page = await pageImage(keeper.library.pageHTML(of: note) ?? "", CGSize(width: 1200, height: 700))
        // Glass doesn't draw over other things off screen: the line is pictured on its own first.
        let lineSize = CGSize(width: ComposerLayout.width + ComposerLayout.inset * 2, height: 380)
        let line = await picture(ComposerView(draft: draft, stage: stage, onKeep: {}, onEscape: {}, onDiscard: {}, onHeight: { _ in }), lineSize)
        await draw(Framed(size: CGSize(width: 1200, height: 700), lights: false) {
            ZStack(alignment: .topLeading) {
                Image(nsImage: page).resizable().frame(width: 1200, height: 700)
                Image(nsImage: line).resizable().frame(width: lineSize.width, height: lineSize.height).offset(x: 600, y: 300)
            }
        }, CGSize(width: 1320, height: 820), "taking.png")
        _ = draft.drop()

        // Talking: what was said shows by the cursor a moment.
        let said = CompanionState()
        said.phase = .carrying
        said.hint = "added"
        said.words = "So this is where the name comes from. Tiro wrote fast enough to keep up with Cicero, which is the whole idea."
        await draw(Framed(size: CGSize(width: 1200, height: 480), lights: false) {
            ZStack(alignment: .topLeading) {
                Image(nsImage: page).resizable().aspectRatio(contentMode: .fill).frame(width: 1200, height: 480, alignment: .top).clipped()
                CompanionView(state: said).offset(x: 610, y: 190)
            }
        }, CGSize(width: 1320, height: 600), "talking.png")
    }

    private func save(_ note: Note, pictures: [String: String] = [:]) async {
        keeper.save(note)
        var files: [(name: String, data: Data)] = []
        for (name, address) in pictures {
            guard let url = URL(string: address), let (data, _) = try? await URLSession.shared.data(from: url) else { continue }
            files.append((name, data))
        }
        if let url = note.source.url, let article = await Articles.read(url: url, bundle: nil, askBrowser: false) {
            files.append((NoteFile.pageHTML, Data(article.page.utf8)))
            files.append((NoteFile.pageText, Data(article.text.utf8)))
        }
        keeper.attach(files, to: note)
    }

    /// A window that's never shown never loads its pictures.
    private func preload(_ note: Note) async {
        let folder = keeper.library.folder(for: note)
        for name in note.images { for pixels in [230, 1000, 2400] { _ = await Thumbnails.shared.load(folder.appendingPathComponent(name), pixels) } }
    }

    /// Off screen, at the screen's scale, with each web page inside drawn in from its own snapshot.
    private func draw(_ view: some View, _ size: CGSize, _ name: String) async {
        let window = NSWindow(contentRect: NSRect(x: -12000, y: -12000, width: size.width, height: size.height), styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: .aqua)
        let hosting = NSHostingView(rootView: view.frame(width: size.width, height: size.height, alignment: .topLeading))
        hosting.frame = NSRect(origin: .zero, size: size)
        window.contentView = hosting
        hosting.layoutSubtreeIfNeeded()
        try? await Task.sleep(for: .seconds(5))
        guard let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds), let context = NSGraphicsContext(bitmapImageRep: rep) else { return }
        hosting.cacheDisplay(in: hosting.bounds, to: rep)
        for web in webViews(in: hosting) {
            guard let snapshot = try? await web.takeSnapshot(configuration: nil) else { continue }
            let frame = web.convert(web.bounds, to: hosting)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = context
            // The host is flipped; drawing goes bottom-up.
            snapshot.draw(in: NSRect(x: frame.minX, y: hosting.isFlipped ? size.height - frame.maxY : frame.minY, width: frame.width, height: frame.height))
            NSGraphicsContext.restoreGraphicsState()
        }
        try? rep.representation(using: .png, properties: [:])?.write(to: out.appendingPathComponent(name))
        print("drew \(name)")
    }

    /// A view on its own, as a picture with a clear background.
    private func picture(_ view: some View, _ size: CGSize) async -> NSImage {
        let window = NSWindow(contentRect: NSRect(x: -12000, y: -12000, width: size.width, height: size.height), styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: .aqua)
        window.backgroundColor = .clear
        window.isOpaque = false
        let hosting = NSHostingView(rootView: view.frame(width: size.width, height: size.height, alignment: .topLeading))
        hosting.frame = NSRect(origin: .zero, size: size)
        window.contentView = hosting
        hosting.layoutSubtreeIfNeeded()
        try? await Task.sleep(for: .seconds(2))
        guard let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else { return NSImage(size: size) }
        hosting.cacheDisplay(in: hosting.bounds, to: rep)
        let image = NSImage(size: size)
        image.addRepresentation(rep)
        return image
    }

    /// A page as it would be read in a browser, as a picture to put things over.
    private func pageImage(_ html: String, _ size: CGSize) async -> NSImage {
        let window = NSWindow(contentRect: NSRect(x: -12000, y: -12000, width: size.width, height: size.height), styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: .aqua)
        let web = WKWebView(frame: NSRect(origin: .zero, size: size))
        web.appearance = NSAppearance(named: .aqua)
        window.contentView = web
        let page = ReaderView.document(html).replacingOccurrences(of: "<body>", with: "<body style=\"background:#fff;padding:56px 120px 0 120px;font-size:17px\">")
        web.loadHTMLString(page, baseURL: URL(string: "https://en.wikipedia.org/"))
        try? await Task.sleep(for: .seconds(4))
        // As plain pixels, so it draws wherever it's put.
        guard let snapshot = try? await web.takeSnapshot(configuration: nil), let tiff = snapshot.tiffRepresentation, let image = NSImage(data: tiff) else { return NSImage(size: size) }
        return image
    }

    private func webViews(in view: NSView) -> [WKWebView] {
        view.subviews.flatMap { sub -> [WKWebView] in (sub as? WKWebView).map { [$0] } ?? webViews(in: sub) }
    }
}

/// A Mac window on a soft ground, for the README: rounded, shadowed, with its traffic lights.
private struct Framed<Content: View>: View {
    let size: CGSize
    var lights = true
    @ViewBuilder let content: () -> Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        ZStack {
            LinearGradient(colors: [Color(red: 0.95, green: 0.93, blue: 0.89), Color(red: 0.87, green: 0.89, blue: 0.93)], startPoint: .topLeading, endPoint: .bottomTrailing)
            content()
                .frame(width: size.width, height: size.height)
                .clipShape(shape)
                .overlay(shape.strokeBorder(Color.black.opacity(0.12), lineWidth: 0.5))
                .overlay(alignment: .topLeading) {
                    if lights {
                        HStack(spacing: 8) {
                            ForEach([Color(red: 1, green: 0.37, blue: 0.34), Color(red: 1, green: 0.74, blue: 0.18), Color(red: 0.16, green: 0.79, blue: 0.25)], id: \.self) {
                                Circle().fill($0).frame(width: 12, height: 12)
                            }
                        }
                        .padding(18)
                    }
                }
                .shadow(color: .black.opacity(0.22), radius: 28, y: 14)
        }
    }
}
