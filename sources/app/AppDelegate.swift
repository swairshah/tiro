import AppKit
import Combine
import SwiftUI
import TiroCore

/// Wires it together: the gesture, the companion by the cursor, the card, the library, the menu.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let keeper = Keeper()
    private let companion = Companion()
    private let gesture = Gesture()
    private let clip = ClipOverlay()
    private lazy var composer = Composer(keeper: keeper, companion: companion)
    private lazy var model = LibraryModel(keeper: keeper)
    private lazy var library = LibraryWindowController(model: model, openSettings: { [weak self] in self?.showSettings() })
    private lazy var settingsModel = SettingsModel(keeper: keeper)
    private lazy var settings = PaperWindow(title: "Tiro Settings", size: SettingsView.size) { SettingsView(model: settingsModel, close: $0) }
    private lazy var guide = PaperWindow(title: "Welcome to Tiro", size: GuideView.size) { GuideView(model: settingsModel, close: $0) }
    private var statusItem: NSStatusItem!
    private var subscriptions: Set<AnyCancellable> = []
    private var aimed: WindowInfo?
    /// What's being read of the window being aimed at, so it's known by the time the keys come up.
    private var glance: (window: CGWindowID, task: Task<ContextReader.Reading, Never>)?
    private let shake = ShakeDetector()
    private let terminated = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
    private var lastAim: CFTimeInterval = 0

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.appearance = Preferences.shared.appearance.nsAppearance
        if let fonts = Bundle.main.urls(forResourcesWithExtension: "ttf", subdirectory: "Fonts") {
            CTFontManagerRegisterFontURLs(fonts as CFArray, .process, true, nil)
        }
        setupMenu()
        setupMainMenu()
        connect()
        library.onVisibilityChange = { [weak self] in self?.syncActivationPolicy() }
        settings.onVisibilityChange = { [weak self] in self?.syncActivationPolicy() }
        guide.onVisibilityChange = { [weak self] in self?.syncActivationPolicy() }
        // Listening to keys raises a system dialog of its own, so that waits until it's allowed.
        if Permission.accessibility.isGranted { startListening() } else { waitForAccessibility() }
        // Only when something's missing. Set up, it starts without a window: the guide is in the menu.
        if !demo, !Permission.allCases.allSatisfy(\.isGranted) { guide.present() }
        if demo { runDemo() }
        // Stopped from a terminal: still keep the note being taken.
        signal(SIGTERM, SIG_IGN)
        terminated.setEventHandler { NSApp.terminate(nil) }
        terminated.resume()
    }

    private func syncActivationPolicy() {
        let anyOpen = library.isVisible || settings.isVisible || guide.isVisible
        let desired: NSApplication.ActivationPolicy = anyOpen ? .regular : .accessory
        if NSApp.activationPolicy() != desired { NSApp.setActivationPolicy(desired) }
    }

    func applicationWillTerminate(_ notification: Notification) {
        composer.flush()
        gesture.stop()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        library.show()
        return false
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    private func waitForAccessibility() {
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard Permission.accessibility.isGranted else { return }
                timer.invalidate()
                guard let self else { return }
                self.startListening()
                let pictures = Permission.screenRecording.isGranted ? "" : " · for pictures, see my menu"
                self.companion.say(Preferences.shared.chord.names.joined(separator: " + ") + pictures, for: 4)
            }
        }
    }

    private func startListening() {
        gesture.start()
        statusItem.button?.image = Self.glyph(eyesOpen: true)
        WebAccessibility.start()
        Debug.log("listening for \(Preferences.shared.chord.names)")
    }

    /// Put the guide and Settings away: System Settings is about to need the room. They stay away;
    /// coming back would land on whatever you'd moved on to.
    private func stepAside() {
        guide.orderOut(nil)
        settings.orderOut(nil)
    }

    // MARK: - The gesture

    private func connect() {
        gesture.onArmed = { [weak self] in self?.armed() }
        gesture.onAim = { [weak self] point in self?.aim(at: point) }
        gesture.onCancelled = { [weak self] in
            _ = self?.clip.end()
            self?.companion.hide()
        }
        gesture.onNote = { [weak self] point in self?.note(at: point) }
        gesture.onMove = { [weak self] point in self?.moved(to: point) }
        composer.catchEscape = { [weak self] seconds, then in self?.gesture.catchEscape(for: seconds, then: then) }
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.activeSpaceDidChangeNotification)
            .sink { [weak self] _ in self?.composer.tuck() }.store(in: &subscriptions)
        gesture.onDouble = { [weak self] in
            guard let self else { return }
            self.composer.inProgress ? self.composer.keep() : self.companion.hide()
        }
        gesture.onClipBegan = { [weak self] point in
            self?.companion.clipping()
            self?.clip.begin(at: point)
        }
        gesture.onClipMoved = { [weak self] point in self?.clip.move(to: point) }
        gesture.onClipEnded = { [weak self] point in self?.clipped(at: point) }

        Preferences.shared.$chord.dropFirst().sink { [weak self] chord in self?.gesture.use(chord) }.store(in: &subscriptions)
        settingsModel.onAllow = { [weak self] in self?.stepAside() }
        settingsModel.onRecording = { [weak self] on in self?.gesture.isPaused = on }
        composer.onKept = { [weak self] in self?.wink() }
    }

    private func armed() {
        shake.reset()
        glance = nil
        if gesture.isSecond, composer.inProgress {
            composer.pressedAgain()
            aimed = nil
            composer.leaveSide()
            // With the line open, the drop on it is the one to look at.
            if !composer.isKey { companion.ready(place: "save it", icon: nil) }
            return
        }
        // From the line itself the keys put it away: nothing to aim at.
        guard !composer.isKey else { return }
        let window = window(at: NSEvent.mouseLocation)
        aimed = window
        look(at: window)
        composer.leaveSide()
        companion.ready(place: window?.owner ?? "Desktop", icon: AppIcons.icon(bundle: window?.bundle))
    }

    private func aim(at point: CGPoint) {
        guard CACurrentMediaTime() - lastAim > 0.06, !composer.isKey, !(gesture.isSecond && composer.inProgress) else { return }
        lastAim = CACurrentMediaTime()
        let window = window(at: point)
        guard window?.id != aimed?.id else { return }
        aimed = window
        look(at: window)
        companion.relabel(place: window?.owner ?? "Desktop", icon: AppIcons.icon(bundle: window?.bundle))
    }

    private func window(at point: CGPoint) -> WindowInfo? { WindowInfo.under(NSScreen.flip(point)) }

    private func look(at window: WindowInfo?) {
        glance = window.map { window in (window.id, Task { await ContextReader.read(window, askBrowser: Preferences.shared.askBrowser) }) }
    }

    private func note(at point: CGPoint) {
        let window = window(at: point)
        composer.press(at: point, window: window, glance: glance?.window == window?.id ? glance?.task : nil)
        glance = nil
        if !composer.isKey, composer.inProgress, companion.state.phase == .ready { companion.state.phase = .clipping }
    }

    /// While a note's being taken, a good shake lets go of it.
    private func moved(to point: CGPoint) {
        guard composer.inProgress, NSEvent.pressedMouseButtons == 0 else { return shake.reset() }
        if shake.feed(x: point.x, y: point.y, at: CACurrentMediaTime()) { composer.discard() }
    }

    private func clipped(at point: CGPoint) {
        let screen = clip.screen
        guard let rect = clip.end(), let screen else {
            // A click, not a drag: an ordinary note.
            return note(at: point)
        }
        let window = WindowInfo.under(CGPoint(x: rect.midX, y: rect.midY))
        Task {
            let image = await ScreenGrabber.region(rect, on: screen.displayID)
            if image == nil { companion.say("allow Screen Recording to clip") }
            composer.clip(image, at: point, window: window)
        }
    }

    // MARK: - Menu

    private func setupMenu() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        // Asleep until it can hear.
        statusItem.button?.image = Self.glyph(eyesOpen: Permission.accessibility.isGranted)
        statusItem.button?.imagePosition = .imageOnly
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = self
        statusItem.menu = menu
    }

    /// The spiral-bound steno pad mark, sized for the menu bar and tinted by it.
    private static func glyph(eyesOpen: Bool) -> NSImage {
        let image = NSImage(size: NSSize(width: 19, height: 19), flipped: true) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            StenoMenuMark.draw(in: context, rect: rect.insetBy(dx: 0.5, dy: 0.5), filled: eyesOpen)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Tiro"
        return image
    }

    /// The one in the menu bar saw that too.
    private func wink() {
        for (delay, open) in [(0.0, false), (0.16, true), (0.34, false), (0.5, true)] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { MainActor.assumeIsolated { self.statusItem.button?.image = Self.glyph(eyesOpen: open) } }
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        if !Permission.accessibility.isGranted {
            menu.addItem(ActionMenuItem("Tiro can't hear its keys yet", enabled: false) {})
            menu.addItem(ActionMenuItem("Allow Accessibility…") { Permission.accessibility.allow() })
            menu.addItem(.separator())
        }
        // Opening the menu moves the pointer; a note from here is about the window in front.
        let front = WindowInfo.front()
        let place = front?.owner.map { " on \($0)" } ?? ""
        menu.addItem(ActionMenuItem(composer.inProgress ? "Add to Note\(place)" : "New Note\(place)") { [weak self] in
            self?.composer.press(at: NSEvent.mouseLocation, window: front)
        })
        if composer.inProgress {
            let keep = ActionMenuItem("Keep Note") { [weak self] in self?.composer.keep() }
            keep.subtitle = "or press the keys twice"
            menu.addItem(keep)
            menu.addItem(ActionMenuItem("Take Back Last Thing") { [weak self] in self?.composer.takeBack() })
            menu.addItem(ActionMenuItem("Let Go of Note") { [weak self] in self?.composer.discard() })
        } else if let letGo = composer.letGo {
            let title = letGo.note.headline
            menu.addItem(ActionMenuItem("Bring Back “\(title.count > 30 ? title.prefix(29) + "…" : title)”") { [weak self] in self?.composer.bringBack() })
        }
        let keys = NSMenuItem(title: "or press \(Preferences.shared.chord.names.joined(separator: " + "))", action: nil, keyEquivalent: "")
        keys.isEnabled = false
        menu.addItem(keys)
        menu.addItem(.separator())
        menu.addItem(ActionMenuItem("Open Tiro") { [weak self] in self?.library.show() })
        let recent = keeper.search(Query(), limit: 6).map(\.note)
        if !recent.isEmpty {
            menu.addItem(.separator())
            for note in recent {
                let title = note.headline
                let item = ActionMenuItem(title.count > 46 ? title.prefix(45) + "…" : title) { [weak self] in self?.open(note.id) }
                item.subtitle = "\(note.source.place) · \(note.createdAt.formatted(.relative(presentation: .named)))"
                if let icon = AppIcons.icon(bundle: note.source.bundle)?.copy() as? NSImage {
                    icon.size = NSSize(width: 16, height: 16)
                    item.image = icon
                }
                menu.addItem(item)
            }
        }
        menu.addItem(.separator())
        for permission in Permission.allCases where !permission.isGranted && permission != .accessibility {
            menu.addItem(ActionMenuItem("Allow \(permission.title)…") { permission.allow() })
        }
        menu.addItem(ActionMenuItem("Welcome Guide…") { [weak self] in self?.guide.present() })
        menu.addItem(ActionMenuItem("Settings…") { [weak self] in self?.showSettings() })
        menu.addItem(NSMenuItem(title: "Quit Tiro", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }

    /// The menu bar's own menus, for when the library is in front.
    private func setupMainMenu() {
        let main = NSMenu()
        func add(_ title: String, _ items: [NSMenuItem]) {
            let item = NSMenuItem(), menu = NSMenu(title: title)
            items.forEach(menu.addItem)
            item.submenu = menu
            main.addItem(item)
        }
        func standard(_ title: String, _ action: String, _ key: String, _ mask: NSEvent.ModifierFlags = .command) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: Selector(action), keyEquivalent: key)
            item.keyEquivalentModifierMask = mask
            return item
        }
        let settings = ActionMenuItem("Settings…") { [weak self] in self?.showSettings() }
        settings.keyEquivalent = ","
        add("Tiro", [settings, .separator(), standard("Hide Tiro", "hide:", "h"), standard("Quit Tiro", "terminate:", "q")])
        add("File", [standard("Close Window", "performClose:", "w")])
        add("Edit", [standard("Undo", "undo:", "z"), standard("Redo", "redo:", "z", [.command, .shift]), .separator(),
                     standard("Cut", "cut:", "x"), standard("Copy", "copy:", "c"), standard("Paste", "paste:", "v"), standard("Select All", "selectAll:", "a")])
        add("Window", [standard("Minimize", "performMiniaturize:", "m"), standard("Zoom", "performZoom:", "")])
        NSApp.mainMenu = main
    }

    private func showSettings() {
        settingsModel.refresh()
        settings.present()
    }

    private func open(_ id: String) {
        library.show()
        model.reveal(id)
    }

    // MARK: - tiro:// links

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls where url.scheme == "tiro" {
            let argument = url.pathComponents.dropFirst().first ?? ""
            let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
            switch url.host() {
            case "note": open(argument)
            case "new": composer.press(at: NSEvent.mouseLocation, window: window(at: NSEvent.mouseLocation))
            case "day":
                library.show()
                if let span = When.span(argument) { model.go(to: span.start) }
            case "search":
                library.show()
                model.searchText = query?.first { $0.name == "q" }?.value ?? ""
            case "settings": showSettings()
            case "guide": guide.present()
            default: library.show()
            }
        }
    }

    // MARK: - Demo

    /// TIRO_DEMO=library|month|all|search:words|note:id|settings|guide|compose|carry shows one
    /// thing without taking over the screen, so its looks can be checked.
    private var demo: Bool { ProcessInfo.processInfo.environment["TIRO_DEMO"] != nil }

    private func runDemo() {
        let parts = (ProcessInfo.processInfo.environment["TIRO_DEMO"] ?? "").split(separator: ":", maxSplits: 1).map(String.init)
        let argument = parts.count > 1 ? parts[1] : ""
        switch parts.first {
        case "month": model.mode = .month; library.show(quietly: true)
        case "all": model.mode = .all; library.show(quietly: true)
        case "search": model.searchText = argument; library.show(quietly: true)
        case "note": library.show(quietly: true); model.reveal(argument)
        case "picture":
            library.show(quietly: true)
            model.reveal(argument)
            model.enlarged = model.open.flatMap { keeper.library.imageURLs(of: $0).first }
        case "settings": settings.orderFront(nil)
        case "guide":
            let window = PaperWindow(title: "Welcome to Tiro", size: GuideView.size) { GuideView(model: settingsModel, page: Int(argument) ?? 0, close: $0) }
            window.orderFront(nil)
        case "quiet": break
        case "selftest": selfTest(pictures: argument)
        case "hearsay": hearsayTest()
        case "interpret":
            // Every window on screen that some interpreter knows, as it would be noted.
            for pid in Set(NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.map(\.processIdentifier)) {
                guard let app = NSRunningApplication(processIdentifier: pid), let bundle = app.bundleIdentifier, argument.isEmpty || bundle == argument else { continue }
                let window = AppWindow(pid: pid, bundle: bundle, title: ProcessInfo.processInfo.environment["TIRO_TITLE"], url: ProcessInfo.processInfo.environment["TIRO_URL"], labels: { [] }, values: { [] })
                guard let found = Interpreters.interpret(window) else { continue }
                print("\(bundle): \(found.title ?? "-") | \(found.subject ?? "-") | open: \(found.reopen ?? found.url ?? "-") | text: \(found.text?.count ?? 0) chars")
                for fact in found.facts { print("    \(fact.key): \(fact.value)") }
            }
            exit(0)
        case "ready": armed()
        case "carry": companion.noted(sheet: NSApp.applicationIconImage, hint: "noted · arXiv", from: nil)
        case "compose", "details":
            let spot = argument.split(separator: ",").compactMap { Double($0) }
            let point = spot.count == 2 ? NSScreen.flip(CGPoint(x: spot[0], y: spot[1])) : NSEvent.mouseLocation
            composer.press(at: point, window: window(at: point), takingKeys: false)
            if parts.first == "details" { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { MainActor.assumeIsolated { self.composer.showDetails() } } }
        default:
            if let span = When.span(argument) { model.go(to: span.start) }
            library.show(quietly: true)
        }
    }

    /// The whole life of a note without a window: TIRO_DEMO=selftest:<a picture> checks it against
    /// the files, and draws the line and the waiting drop into TIRO_OUT.
    private func selfTest(pictures path: String) {
        guard let image = NSImage(contentsOfFile: path)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { exit(2) }
        let root = keeper.library.root, fm = FileManager.default
        func files() -> [String] {
            (fm.enumerator(atPath: root.path)?.allObjects as? [String] ?? []).filter { !$0.contains(".tiro") && $0.contains(".") }.map { ($0 as NSString).lastPathComponent }.sorted()
        }
        func check(_ what: String, _ ok: Bool) { print((ok ? "ok    " : "FAIL  ") + what) }
        func wait(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
        Task {
            let draft = Draft(keeper: keeper)
            draft.pickUp(nil)
            await wait(1)
            check("a first look alone isn't a file", files().isEmpty)
            draft.text = "compare these"
            await wait(1.2)
            check("typing makes one", files() == ["note.md"])
            draft.paste(image)
            draft.paste(image)
            await wait(1.5)
            check("clips are written", files().filter { $0.hasPrefix("clip") } == ["clip-1.png", "clip-2.png"])
            check("as pieces", keeper.note(draft.id)?.pieces.count == 2)
            renderSample(draft)
            check("esc takes back a clip", draft.takeBack() == "the clip")
            await wait(1.5)
            check("and its file", !files().contains("clip-2.png"))
            draft.putBack()
            await wait(1.5)
            check("⌘Z brings it back", files().contains("clip-2.png") && draft.captures.count == 3)
            _ = draft.takeBack(); _ = draft.takeBack()
            check("then the words", draft.takeBack() == "words" && draft.text.isEmpty)
            draft.text = "again"
            let dropped = draft.drop()
            await wait(0.5)
            check("shake lets go of it all", files().isEmpty && dropped != nil)
            if let dropped { keeper.restore(dropped.note, from: dropped.trashed) }
            check("and it can be brought back", keeper.note(draft.id) != nil)
            let kept = Draft(keeper: keeper)
            kept.pickUp(nil, clip: image)
            kept.finish()
            await wait(1.5)
            check("a clip alone is kept", keeper.note(kept.id)?.images == ["clip-1.png"])
            exit(0)
        }
    }

    /// Talking into a note, against a stand-in for Hearsay named by TIRO_HEARSAY (scripts/fake-hearsay.py).
    private func hearsayTest() {
        func check(_ what: String, _ ok: Bool) { print((ok ? "ok    " : "FAIL  ") + what) }
        func wait(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
        Task {
            let draft = Draft(keeper: keeper), link = HearsayLink()
            var heard: [String] = []
            link.onEvent = { event in
                switch event {
                case .listening: heard.append("listening")
                case .writing: heard.append("writing")
                case .heard(let words): heard.append("heard"); draft.say(words)
                case .missed: heard.append("missed")
                }
            }
            draft.pickUp(nil)
            draft.text = "First thought."
            draft.pause()
            link.hold()
            await wait(2.5)
            check("listens, writes, hears", Array(heard.prefix(3)) == ["listening", "writing", "heard"])
            check("what's said follows what's typed", draft.text == "First thought.\n\nsaid this")
            check("esc takes back what was said", draft.takeBack() == "words" && draft.text == "First thought.")
            while heard.last != "listening" { await wait(0.05) }
            link.release()
            check("a note done mid-sentence waits for the words", link.isBusy)
            if let out = ProcessInfo.processInfo.environment["TIRO_OUT"] {
                renderSide(hearing: .listening, sheet: nil, to: URL(fileURLWithPath: out).appendingPathComponent("side-listening.png"))
            }
            draft.finish()
            await wait(2.5)
            check("and they still arrive", draft.text == "First thought.\n\nand this")
            check("then the route is given back", !link.isBusy && heard.suffix(2) == ["writing", "heard"])
            exit(0)
        }
    }

    private func renderSide(hearing: Hearing?, sheet: NSImage?, to url: URL) {
        let side = SideDrop.State()
        side.visible = true
        side.count = 1
        side.sheet = sheet
        side.hearing = hearing
        let window = NSWindow(contentRect: NSRect(x: -9000, y: -9000, width: SideDrop.size.width, height: SideDrop.size.height), styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: .aqua)
        let hosting = NSHostingView(rootView: SideDropView(state: side, onClick: {}).background(Color(white: 0.93)))
        hosting.frame = NSRect(origin: .zero, size: SideDrop.size)
        window.contentView = hosting
        hosting.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        guard let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else { return }
        hosting.cacheDisplay(in: hosting.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }

    private func renderSample(_ draft: Draft) {
        guard let out = ProcessInfo.processInfo.environment["TIRO_OUT"] else { return }
        func draw(_ view: some View, _ size: CGSize, _ name: String) {
            let window = NSWindow(contentRect: NSRect(x: -9000, y: -9000, width: size.width, height: size.height), styleMask: [.borderless], backing: .buffered, defer: false)
            window.appearance = NSAppearance(named: .aqua)
            let hosting = NSHostingView(rootView: view.background(Color(white: 0.93)))
            hosting.frame = NSRect(origin: .zero, size: size)
            window.contentView = hosting
            hosting.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.4))
            guard let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else { return }
            hosting.cacheDisplay(in: hosting.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out).appendingPathComponent(name))
        }
        for details in [false, true] {
            let stage = ComposerView.Stage()
            stage.open = true
            stage.showsDetails = details
            draw(ComposerView(draft: draft, stage: stage, onKeep: {}, onEscape: {}, onDiscard: {}, onHeight: { _ in }), CGSize(width: 380, height: details ? 400 : 120), details ? "details.png" : "line.png")
        }
        let side = SideDrop.State()
        side.visible = true
        side.count = 3
        side.sheet = draft.pictures.last?.preview
        draw(SideDropView(state: side, onClick: {}), SideDrop.size, "side.png")
    }
}
