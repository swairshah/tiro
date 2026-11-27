import AppKit
import ImageIO
import TiroCore

/// The app's hold on the library: writes notes, keeps the index following the files (whoever
/// changed them), and says when something changed.
@MainActor
final class Keeper: ObservableObject {
    /// Goes up whenever the library may look different.
    @Published private(set) var revision = 0 { didSet { pictureCache = [:] } }
    private var pictureCache: [String: [URL]] = [:]
    private(set) var library = Library.standard()
    private var index: Index?
    private var stream: FSEventStreamRef?
    private let queue = DispatchQueue(label: "tiro.keeper", qos: .userInitiated)
    private var syncing = false
    private var syncAgain = false

    init() { open() }

    private func open() {
        try? FileManager.default.createDirectory(at: library.root, withIntermediateDirectories: true)
        do { index = try Index(library: library) } catch { NSLog("[Tiro] index: \(error)") }
        watch()
        sync()
    }

    /// Point at another folder. Notes stay where they are; nothing is moved.
    func use(folder: URL) {
        UserDefaults.standard.set(folder.path, forKey: Library.folderKey)
        UserDefaults.standard.synchronize()
        library = Library(root: folder)
        open()
        revision += 1
    }

    // MARK: - Asking (fast: the index answers)

    func search(_ query: Query, limit: Int = 400) -> [Hit] { attempt([]) { try $0.search(query, limit: limit) } }
    func days() -> [String: Int] { attempt([:]) { try $0.days() } }
    func places() -> [Place] { attempt([]) { try $0.places() } }
    func tags() -> [(tag: String, count: Int)] { attempt([]) { try $0.tags() } }
    func count() -> Int { attempt(0) { try $0.count() } }
    func note(_ id: String) -> Note? { attempt(nil) { try $0.note(id: id) } }

    /// The note's pictures, looked up on disk once (lists ask for them on every redraw).
    func pictures(of note: Note) -> [URL] {
        if let hit = pictureCache[note.id] { return hit }
        let urls = library.imageURLs(of: note)
        // Not all written yet: ask again.
        if urls.count == note.images.count { pictureCache[note.id] = urls }
        return urls
    }

    func notes(onPage url: String) -> [Note] {
        var query = Query()
        query.pageURL = url
        return search(query, limit: 20).map(\.note)
    }

    private func attempt<T>(_ fallback: T, _ body: (Index) throws -> T) -> T {
        guard let index else { return fallback }
        do { return try body(index) } catch {
            NSLog("[Tiro] index: \(error)")
            return fallback
        }
    }

    // MARK: - Changing

    func save(_ note: Note) {
        do { try library.write(note) } catch { NSLog("[Tiro] can't save \(note.id): \(error)") }
        syncNow()
    }

    private var articlesTried: Set<String> = []

    /// The article on the page of a note kept before pages were read for reading: read once,
    /// as the site serves it, and kept beside the note as page.html.
    func readArticle(of note: Note) async -> String? {
        guard library.pageHTML(of: note) == nil, note.source.kind == .web, let url = note.source.url, Preferences.shared.keepText,
              !Privacy.isSecretive(bundle: note.source.bundle), articlesTried.insert(note.id).inserted,
              let article = await Articles.read(url: url, bundle: nil, askBrowser: false) else { return nil }
        attach([(NoteFile.pageHTML, Data(article.page.utf8))], to: note)
        return article.page
    }

    /// Files beside the note, written off the main thread.
    func attach(_ files: [(name: String, data: Data)], to note: Note) {
        guard !files.isEmpty else { return }
        let library = library
        queue.async {
            // The note may have been let go of meanwhile; don't leave its pictures behind.
            let file = library.folder(for: note).appendingPathComponent(NoteFile.name)
            guard FileManager.default.fileExists(atPath: file.path) else { return }
            for file in files { try? library.attach(file.data, named: file.name, to: note) }
            DispatchQueue.main.async { MainActor.assumeIsolated { self.sync() } }
        }
    }

    /// Take files away from a note that's still being taken. (What was read off its pictures goes
    /// too, to be read again from the ones left.)
    func detach(_ names: [String], from note: Note) {
        let folder = library.folder(for: note)
        queue.async {
            for name in names + [NoteFile.screenText] { try? FileManager.default.removeItem(at: folder.appendingPathComponent(name)) }
        }
    }

    /// To the Trash; hand the result back to `restore` to undo.
    func trash(_ note: Note) -> URL? {
        let url = try? library.trash(note)
        syncNow()
        return url ?? nil
    }

    func restore(_ note: Note, from trashed: URL) {
        try? library.restore(note, from: trashed)
        syncNow()
    }

    // MARK: - Following the files

    /// Right away, for changes of our own: what's on screen must not lag behind what was done.
    private func syncNow() {
        _ = attempt(false) { try $0.sync() }
        revision += 1
    }

    private func sync() {
        guard !syncing else { syncAgain = true; return }
        syncing = true
        let library = library
        queue.async {
            // Its own connection: the main thread's answers questions meanwhile.
            let changed = (try? Index(library: library).sync()) ?? false
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.syncing = false
                    if changed { self.revision += 1 }
                    self.readPictures()
                    if self.syncAgain {
                        self.syncAgain = false
                        self.sync()
                    }
                }
            }
        }
    }

    // MARK: - Reading pictures

    private let reader = DispatchQueue(label: "tiro.pictures", qos: .utility)
    private var reading: Set<String> = []

    /// Read the words off any recent picture that hasn't been read: a note just taken, one Tiro
    /// was quit in the middle of, one the command line added. (The first ever read can take half a
    /// minute while macOS readies its model; after that it's a blink.)
    private func readPictures() {
        guard Preferences.shared.keepText else { return }
        let library = library
        for note in search(Query(), limit: 300).map(\.note) where !note.images.isEmpty && !reading.contains(note.id) {
            let folder = library.folder(for: note), pictures = library.imageURLs(of: note)
            guard pictures.count == note.images.count else { continue }
            // Pictures of whole pages, and the ones picked out of them: kept apart, so what's in a
            // picture you chose counts for more in a search than a window's tab strip.
            let shots = pictures.filter { Timeline.isPageShot($0.lastPathComponent) }
            let picked = pictures.filter { !Timeline.isPageShot($0.lastPathComponent) }
            let jobs = [(folder.appendingPathComponent(NoteFile.screenText), shots), (folder.appendingPathComponent(NoteFile.pictureText), picked)]
                .filter { !$0.1.isEmpty && Self.isStale($0.0, $0.1) }
            guard !jobs.isEmpty else { continue }
            reading.insert(note.id)
            reader.async {
                for (file, read) in jobs {
                    let words = read.compactMap { picture -> String? in
                        let source = CGImageSourceCreateWithURL(picture as CFURL, nil)
                        return source.flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }.flatMap(ScreenGrabber.words)
                    }
                    if FileManager.default.fileExists(atPath: file.deletingLastPathComponent().path) {
                        // Written even when there were no words, so it isn't read again.
                        try? words.joined(separator: "\n\n").write(to: file, atomically: true, encoding: .utf8)
                    }
                }
                DispatchQueue.main.async { MainActor.assumeIsolated { _ = self.reading.remove(note.id) } }
            }
        }
    }

    /// Not read yet, or a picture has arrived since.
    private static func isStale(_ file: URL, _ pictures: [URL]) -> Bool {
        func date(_ url: URL) -> Date? { try? FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date }
        guard let read = date(file) else { return true }
        return pictures.contains { (date($0) ?? .distantPast) > read }
    }

    private func watch() {
        if let stream {
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
        }
        let callback: FSEventStreamCallback = { _, info, count, paths, _, _ in
            guard let info else { return }
            let keeper = Unmanaged<Keeper>.fromOpaque(info).takeUnretainedValue()
            let list = unsafeBitCast(paths, to: NSArray.self) as? [String] ?? []
            // The index's own writes are in there too.
            guard list.contains(where: { !$0.contains("/.tiro") }) else { return }
            MainActor.assumeIsolated { keeper.sync() }
        }
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(), retain: nil, release: nil, copyDescription: nil)
        let flags = UInt32(kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagNoDefer | kFSEventStreamCreateFlagFileEvents)
        guard let stream = FSEventStreamCreate(nil, callback, &context, [library.root.path] as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.4, flags) else { return }
        FSEventStreamSetDispatchQueue(stream, .main)
        FSEventStreamStart(stream)
        self.stream = stream
    }

    // MARK: - Going back

    /// Open where the note was taken: the page (scrolled to what was selected), the document, or the app.
    func revisit(_ note: Note) { revisit(note.source, quote: note.quote) }

    func revisit(_ source: NoteSource, quote: String?) {
        let workspace = NSWorkspace.shared
        let app = source.bundle.flatMap { workspace.urlForApplication(withBundleIdentifier: $0) }
        if let link = source.reopen, Reopen.isSafe(link), let url = URL(string: link) {
            // A web page goes back to the browser it was in; the rest say for themselves what opens them.
            if source.kind == .web, let app { workspace.open([url], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration()) } else { workspace.open(url) }
            return
        }
        var address = source.url.flatMap { Reopen.isSafe($0) ? URL(string: Page.link($0, to: quote)) : nil }
        if let file = address, file.isFileURL {
            // A terminal runs the files it's given, so it's only ever given a folder.
            var isFolder: ObjCBool = false
            let exists = FileManager.default.fileExists(atPath: file.path, isDirectory: &isFolder)
            let runs = Terminals.bundles.contains(source.bundle ?? "") && !isFolder.boolValue
            if !exists || runs || (!isFolder.boolValue && FileManager.default.isExecutableFile(atPath: file.path)) { address = nil }
        }
        switch (address, app) {
        case let (address?, app?): workspace.open([address], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
        case let (address?, nil): workspace.open(address)
        case let (nil, app?): workspace.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
        case (nil, nil): break
        }
    }

    func copyMarkdown(_ note: Note) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(Export.markdown(note, in: library), forType: .string)
    }

    func reveal(_ note: Note) {
        NSWorkspace.shared.activateFileViewerSelecting([library.folder(for: note).appendingPathComponent(NoteFile.name)])
    }
}
