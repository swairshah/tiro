import AppKit
import SwiftUI
import TiroCore

/// The note being taken. It can gather from many places before it's kept; what's known about each
/// arrives while you read on. It's on disk from early on, so nothing is lost.
@MainActor
final class Draft: ObservableObject {
    struct Picture: Identifiable {
        let id = UUID()
        let image: CGImage
        let preview: NSImage
        /// Drawn around (or pasted) by hand, rather than the whole window.
        let isClip: Bool
        let name: String

        init(_ image: CGImage, isClip: Bool, name: String) {
            self.image = image
            self.isClip = isClip
            self.name = name
            // It's shown small; a small copy keeps the animation light.
            let scale = min(1, 480 / CGFloat(max(image.width, image.height)))
            let size = CGSize(width: max(1, CGFloat(image.width) * scale), height: max(1, CGFloat(image.height) * scale))
            let context = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
                                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            context?.interpolationQuality = .high
            context?.draw(image, in: CGRect(origin: .zero, size: size))
            preview = NSImage(cgImage: context?.makeImage() ?? image, size: size)
        }
    }

    /// One thing picked up: a page, with what was selected on it, or a clip of one.
    struct Capture: Identifiable {
        let id = UUID()
        var at = Date()
        var source: NoteSource
        var quote: String?
        var pictures: [Picture] = []
        var pageText: String?
        /// Words said aloud, through Hearsay.
        var said: String?
        /// The page's article, cleaned up for reading.
        var article: Article?

        var isClip: Bool { pictures.contains(where: \.isClip) }
        /// The page's own picture, for context.
        var pageShot: Picture? { pictures.first { !$0.isClip } }
    }

    private enum State { case open, kept, dropped }

    @Published private var gathering = Gathering<Capture>()
    /// Pages still being read.
    @Published private var readings = 0
    /// Earlier notes about the page it was started on.
    @Published private(set) var earlier: [Note] = []
    private var state = State.open

    let id = Note.newID()
    let startedAt = Date()
    private let keeper: Keeper
    private var saving: DispatchWorkItem?
    private var onDisk = false
    private var writtenPictures: Set<UUID> = []
    private var writtenText: String?
    private var writtenArticles: String?
    private var pictureCount = (pages: 0, clips: 0)

    init(keeper: Keeper) { self.keeper = keeper }

    // MARK: - What's in it

    var text: String {
        get { gathering.text }
        set {
            guard newValue != gathering.text else { return }
            gathering.type(newValue)
            changed()
        }
    }

    var captures: [Capture] { gathering.items }
    var pictures: [Picture] { captures.flatMap(\.pictures) }
    var isBlank: Bool { gathering.isBlank }
    var isEmpty: Bool { gathering.isEmpty }
    var isReading: Bool { readings > 0 }
    var isDropped: Bool { state == .dropped }
    /// Nothing in it but the page it was started on.
    var isUntouched: Bool {
        isBlank && captures.count <= 1 && captures.allSatisfy { $0.quote == nil && !$0.isClip && $0.said == nil }
    }
    var canPutBack: Bool { gathering.canPutBack }
    /// Where it was taken last: what a line typed now is most likely about.
    var latest: NoteSource { captures.last?.source ?? .desktop }
    var placeCount: Int { Set(captures.map { $0.source.url.map(Page.key) ?? $0.source.placeKey + ($0.source.window ?? "") }).count }

    func has(quote: String) -> Bool {
        func plain(_ s: String) -> String { s.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
        return captures.contains { $0.quote.map(plain) == plain(quote) }
    }

    func has(page source: NoteSource) -> Bool {
        captures.contains { capture in
            // A terminal's window is the same place whatever runs in it, as long as it's the same folder.
            if let a = capture.source.url, let b = source.url { return Page.key(a) == Page.key(b) && capture.source.placeKey == source.placeKey }
            return capture.source.placeKey == source.placeKey && capture.source.window == source.window
        }
    }

    // MARK: - Picking things up

    /// Take in what's in a window: its picture, its address, the selection and (in no hurry) its
    /// text. `glance` is a reading already under way.
    func pickUp(_ window: WindowInfo?, clip: CGImage? = nil, glance: Task<ContextReader.Reading, Never>? = nil) {
        var capture = Capture(source: window?.source ?? .desktop)
        if let clip { capture.pictures = [picture(clip, isClip: true)] }
        let id = capture.id, isFirst = captures.isEmpty
        withAnimation(.spring(response: 0.34, dampingFraction: 0.8)) { gathering.add(capture) }
        changed()
        guard let window else { return }
        let preferences = Preferences.shared
        let secretive = Privacy.isSecretive(bundle: window.bundle)
        // One picture of each page, for context: not again for each thing picked up on it.
        let wantsPage = preferences.keepPicture && !secretive && !pictured(window.source, except: id)
        readings += 1
        Task {
            defer { readings -= 1 }
            async let shot = wantsPage ? ScreenGrabber.window(window.id) : nil
            let found = await ContextReader.read(window, glance: glance)
            guard state != .dropped else { return }
            // A selection left over from before isn't what a clip is about.
            let selection = found.selection.flatMap { (clip == nil || isFirst) && !has(quote: $0) ? $0 : nil }
            withAnimation(.spring(response: 0.34, dampingFraction: 0.82)) {
                gathering.update(id) {
                    $0.source = found.source
                    $0.quote = selection
                }
                if isFirst, let url = found.source.url { earlier = keeper.notes(onPage: url).filter { $0.id != self.id } }
            }
            if let image = await shot, state != .dropped, !pictured(found.source, except: id) {
                let page = picture(image, isClip: false)
                withAnimation(.spring(response: 0.4, dampingFraction: 0.72)) { gathering.update(id) { $0.pictures.insert(page, at: 0) } }
            }
            settled()
            // Each page read once, however many things are picked up on it.
            let read = captures.contains { $0.id != id && $0.pageText != nil && Timeline.samePlace($0.source, found.source) }
            guard preferences.keepText, !secretive, !read else { return }
            var words = found.text
            if words == nil { words = await ContextReader.pageText(window) }
            gathering.update(id) { $0.pageText = words }
            settled()
            // Then, in no hurry, the article on it, as a reader would show it.
            guard found.source.kind == .web, let url = found.source.url,
                  let article = await Articles.read(url: url, bundle: window.bundle, askBrowser: preferences.askBrowser, window: window),
                  state != .dropped else { return }
            gathering.update(id) {
                $0.article = article
                $0.pageText = article.text
            }
            settled()
        }
    }

    /// Words said aloud (through Hearsay), where they were said among the rest: one thing, for esc
    /// to take back. They still count once the note's kept, if they were on their way; not once
    /// it's let go.
    func say(_ words: String, at time: Date = Date()) {
        add(Capture(at: time, source: source(at: time), said: words), at: time)
    }

    /// A picture taken while talking (Hearsay's screenshot key), where it was taken.
    func show(_ image: CGImage, at time: Date) {
        add(Capture(at: time, source: source(at: time), pictures: [picture(image, isClip: true)]), at: time)
    }

    /// What was being looked at, at that time.
    private func source(at time: Date) -> NoteSource {
        captures.last { $0.at <= time && $0.said == nil }?.source ?? latest
    }

    private func add(_ capture: Capture, at time: Date) {
        guard state != .dropped else { return }
        // Never before the first: that's what the note was started on.
        let index = captures.firstIndex { $0.at > time }.map { max($0, 1) }
        gathering.pause()
        withAnimation(.spring(response: 0.34, dampingFraction: 0.8)) { gathering.add(capture, at: index) }
        state == .kept ? write() : changed()
    }

    /// The page already has its picture.
    private func pictured(_ source: NoteSource, except id: UUID) -> Bool {
        captures.contains { capture in
            guard capture.id != id, capture.pageShot != nil else { return false }
            if source.url == nil, capture.source.url != nil { return capture.source.bundle == source.bundle && capture.source.window == source.window }
            return Timeline.samePlace(capture.source, source)
        }
    }

    /// A place already known, without a window to read (the README's pictures).
    func pickUp(_ source: NoteSource, quote: String? = nil) {
        gathering.add(Capture(source: source, quote: quote))
        changed()
    }

    /// A picture from the clipboard.
    func paste(_ image: CGImage) {
        let source = captures.last?.source ?? .desktop
        withAnimation(.spring(response: 0.34, dampingFraction: 0.8)) {
            gathering.add(Capture(source: source, pictures: [picture(image, isClip: true)]))
        }
        changed()
    }

    private func picture(_ image: CGImage, isClip: Bool) -> Picture {
        if isClip {
            pictureCount.clips += 1
            return Picture(image, isClip: true, name: "clip-\(pictureCount.clips).png")
        }
        pictureCount.pages += 1
        return Picture(image, isClip: false, name: pictureCount.pages == 1 ? "screenshot.jpg" : "screenshot-\(pictureCount.pages).jpg")
    }

    // MARK: - Taking things back

    /// Undo the last thing done. Says what it was; nil when there was nothing left.
    func takeBack() -> String? {
        guard let took = withAnimation(.spring(response: 0.3, dampingFraction: 0.85), { gathering.takeBack() }) else { return nil }
        changed()
        switch took {
        case .text: return "words"
        case .item(let capture):
            forget(capture.pictures)
            if capture.said != nil { return "what you said" }
            return capture.isClip ? "the picture" : (capture.quote != nil ? "the highlight" : "the page")
        }
    }

    func putBack() {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { _ = gathering.putBack() }
        changed()
    }

    /// The strip was opened or put away: what's typed next is a new thing to take back.
    func pause() { gathering.pause() }

    func removeQuote(of capture: Capture) {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { gathering.update(capture.id) { $0.quote = nil } }
        tidy(capture.id)
    }

    func remove(_ picture: Picture, of capture: Capture) {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { gathering.update(capture.id) { $0.pictures.removeAll { $0.id == picture.id } } }
        forget([picture])
        tidy(capture.id)
    }

    /// A later capture with nothing left in it goes; the first stays, for the place it names.
    private func tidy(_ id: UUID) {
        if let capture = captures.first(where: { $0.id == id }), id != captures.first?.id, capture.quote == nil, capture.pictures.isEmpty {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { _ = gathering.remove(id) }
        }
        changed()
    }

    private func forget(_ pictures: [Picture]) {
        let written = pictures.filter { writtenPictures.remove($0.id) != nil }
        if !written.isEmpty { keeper.detach(written.map(\.name), from: note) }
    }

    // MARK: - On disk

    private func changed() {
        guard state == .open else { return }
        saving?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                // The first look at a page isn't worth a file until something's made of it.
                guard let self, self.state == .open, self.onDisk || !self.isBlank || self.captures.count > 1 else { return }
                self.write()
            }
        }
        saving = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7, execute: work)
    }

    /// Something that was being read has arrived.
    private func settled() {
        if state == .kept || (state == .open && onDisk) { write() }
    }

    /// It's being kept around while you read on: worth a file now.
    func hold() { if state == .open, !isEmpty { write() } }

    private var note: Note {
        let first = captures.first
        return Note(
            id: id, text: text.trimmingCharacters(in: .newlines), createdAt: startedAt, updatedAt: Date(), source: first?.source ?? .desktop,
            quote: first?.quote, images: pictures.map(\.name),
            pieces: captures.dropFirst().map { NotePiece(at: $0.at, source: $0.source, quote: $0.quote, images: $0.pictures.map(\.name), said: $0.said) }
        )
    }

    private func write() {
        onDisk = true
        let note = note
        keeper.save(note)
        for picture in pictures where writtenPictures.insert(picture.id).inserted {
            let image = picture.image, isClip = picture.isClip, name = picture.name, keeper = keeper
            Task.detached(priority: .userInitiated) {
                guard let data = isClip ? ScreenGrabber.png(image) : ScreenGrabber.jpeg(image) else { return }
                await keeper.attach([(name, data)], to: note)
            }
        }
        // Each page's text once, however many things were picked up on it.
        var seen = Set<String>()
        let pages = captures.compactMap { c in c.pageText.map { (c.source, $0) } }.filter { seen.insert($0.0.url.map(Page.key) ?? $0.1).inserted }
        let words = pages.count == 1 ? pages[0].1 : pages.map { "# \($0.0.reading ?? $0.0.place)\n\n\($0.1)" }.joined(separator: "\n\n")
        if Preferences.shared.keepText, !words.isEmpty, words != writtenText {
            writtenText = words
            keeper.attach([(NoteFile.pageText, Data(words.utf8))], to: note)
        }
        var read = Set<String>()
        let articles = captures.compactMap(\.article).filter { read.insert(Page.key($0.url)).inserted }.map(\.page).joined(separator: "\n")
        if Preferences.shared.keepText, !articles.isEmpty, articles != writtenArticles {
            writtenArticles = articles
            keeper.attach([(NoteFile.pageHTML, Data(articles.utf8))], to: note)
        }
    }

    /// Keep it. Anything still being read is added when it arrives.
    func finish() {
        guard state == .open else { return }
        saving?.cancel()
        state = .kept
        write()
    }

    /// Let go of all of it. What had been gathered goes to the Trash, so it can be brought back.
    @discardableResult
    func drop() -> (note: Note, trashed: URL)? {
        saving?.cancel()
        if state == .open, !onDisk, !isBlank || captures.count > 1 { write() }
        state = .dropped
        guard onDisk, let trashed = keeper.trash(note) else { return nil }
        return (note, trashed)
    }
}
