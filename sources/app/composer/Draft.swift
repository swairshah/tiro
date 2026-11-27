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
        let at = Date()
        var source: NoteSource
        var quote: String?
        var pictures: [Picture] = []
        var pageText: String?

        var isClip: Bool { pictures.contains(where: \.isClip) }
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
        // A clip added to a page already pictured doesn't need the whole page again.
        let wantsPage = preferences.keepPicture && !secretive && (clip == nil || isFirst)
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
            if let image = await shot, state != .dropped {
                let page = picture(image, isClip: false)
                withAnimation(.spring(response: 0.4, dampingFraction: 0.72)) { gathering.update(id) { $0.pictures.insert(page, at: 0) } }
            }
            settled()
            guard preferences.keepText, !secretive, clip == nil || isFirst else { return }
            var words = found.text
            if words == nil { words = await ContextReader.pageText(window) }
            gathering.update(id) { $0.pageText = words }
            settled()
        }
    }

    /// Words said aloud (through Hearsay), after what's typed: one thing, for esc to take back.
    /// They still count once the note's kept, if they were on their way; not once it's let go.
    func say(_ words: String) {
        guard state != .dropped else { return }
        let typed = gathering.text.trimmingCharacters(in: .whitespacesAndNewlines)
        // A thought of its own after a finished sentence; otherwise it carries on the one being written.
        let gap = typed.isEmpty ? "" : (typed.last.map { ".!?".contains($0) } == true ? "\n\n" : " ")
        gathering.pause()
        withAnimation(.easeOut(duration: 0.2)) { gathering.type(typed + gap + words) }
        gathering.pause()
        state == .kept ? write() : changed()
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
            return capture.isClip ? "the clip" : (capture.quote != nil ? "the selection" : "the page")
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
            pieces: captures.dropFirst().map { NotePiece(at: $0.at, source: $0.source, quote: $0.quote, images: $0.pictures.map(\.name)) }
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
