import AppKit
import SwiftUI
import TiroCore

/// Takes typing without activating Tiro, so the app being read stays in front (like Spotlight).
final class ComposerPanel: NSPanel {
    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .floating
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        becomesKeyOnlyIfNeeded = false
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        sharingType = Debug.capturable ? .readOnly : .none
        title = "Tiro note"
    }

    /// Something else took the keyboard: a click back on the page, another app, another Space.
    var onResign: (() -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func resignKey() {
        super.resignKey()
        onResign?()
    }
}

/// Runs the note being taken, from the first press of the keys until it's kept or let go.
///
///     press the keys          start; later, add what's selected (or come back to write)
///     hold and drag           add a clip
///     click back on the page  put the line away; Tiro waits at the side
///     return                  keep it
///     press the keys twice    keep it, from anywhere
///     esc                     take back the last thing
///     hold right option       say it (with Hearsay running)
///     shake                   let go of all of it
@MainActor
final class Composer {
    private let keeper: Keeper
    private let companion: Companion
    private let side = SideDrop()
    private let voice = HearsayLink()
    /// The note the words being said are for, even if it's kept before they arrive.
    private var voiceDraft: Draft?
    private var panel: ComposerPanel?
    private var draft: Draft?
    private var stage = ComposerView.Stage()
    private var keptKeys = true
    /// A press that's waiting to see whether it's the first of two.
    private var pending: Task<Void, Never>?
    var onKept: (() -> Void)?
    /// For the next few seconds, esc means "take that back" wherever the keyboard is.
    var catchEscape: ((_ seconds: TimeInterval, _ then: @escaping () -> Void) -> Void)?
    /// The last note that was let go of, until another is.
    private(set) var letGo: (note: Note, trashed: URL)?

    init(keeper: Keeper, companion: Companion) {
        self.keeper = keeper
        self.companion = companion
        // Wherever the one by the cursor goes away while a note's being taken, it goes to the side.
        companion.handsOver = { [weak self] center in self?.wait(from: center) ?? false }
        side.onClick = { [weak self] center in self?.open(at: CGPoint(x: center.x - ComposerLayout.width - 60, y: center.y + 14)) }
        voice.onEvent = { [weak self] event in self?.hearing(event) }
    }

    /// A note is being taken, whether its line is open or it's waiting at the side.
    var inProgress: Bool { draft != nil }
    var isKey: Bool { panel?.isKeyWindow ?? false }
    private var isOpen: Bool { panel != nil }

    /// Tiro is needed by the cursor; there's only one of it.
    func leaveSide() { side.hide() }

    // MARK: - Picking things up

    /// The keys were pressed and let go over `window`.
    func press(at point: CGPoint, window: WindowInfo?, glance: Task<ContextReader.Reading, Never>? = nil, takingKeys: Bool = true) {
        guard let draft else { return start(at: point, window: window, glance: glance, takingKeys: takingKeys) }
        // From the line itself: back to the page.
        if isKey { return tuck() }
        pending?.cancel()
        let reading = window.map { window in glance ?? Task { await ContextReader.read(window, glance: nil) } }
        pending = Task {
            try? await Task.sleep(for: .seconds(ChordDetector.doubleWindow + 0.02))
            guard !Task.isCancelled else { return }
            guard let window, let found = await reading?.value else { return open(at: point) }
            guard !Task.isCancelled else { return }
            guard self.draft === draft else { return companion.hide() }
            let selected = found.selection.map { !draft.has(quote: $0) } ?? false
            let elsewhere = !draft.has(page: found.source)
            if selected || elsewhere { draft.pickUp(window, glance: Task { found }) }
            // Something selected is added without stopping to write about it; press again to.
            selected ? added("added", sheet: nil) : open(at: point)
        }
    }

    /// The keys are down again: whatever the last press was about to do, this one decides.
    func pressedAgain() {
        pending?.cancel()
        pending = nil
    }

    /// A piece of the screen was drawn around. nil if it couldn't be pictured.
    func clip(_ image: CGImage?, at point: CGPoint, window: WindowInfo?) {
        guard let draft else { return start(at: point, window: window, clip: image) }
        guard let image else { return }
        draft.pickUp(window, clip: image)
        added("clipped", sheet: draft.captures.last?.pictures.first?.preview)
    }

    private func start(at point: CGPoint, window: WindowInfo?, clip: CGImage? = nil, glance: Task<ContextReader.Reading, Never>? = nil, takingKeys: Bool = true) {
        let draft = Draft(keeper: keeper)
        self.draft = draft
        keptKeys = takingKeys
        draft.pickUp(window, clip: clip, glance: glance)
        voice.hold()
        open(at: point)
    }

    private func added(_ what: String, sheet: NSImage?) {
        guard let draft else { return }
        if isOpen { return companion.hide(animated: true) }
        companion.added(sheet: sheet ?? draft.pictures.last?.preview, hint: "\(what) · esc takes it back")
        catchEscape?(3.5) { [weak self] in self?.takeBack() }
    }

    // MARK: - Talking

    /// Hearsay's key, held while a note's open.
    private func hearing(_ event: HearsayLink.Event) {
        switch event {
        case .listening:
            voiceDraft = draft
            show(.listening)
        case .writing:
            show(.writing)
        case .heard(let words):
            let target = voiceDraft ?? draft
            voiceDraft = nil
            show(nil)
            guard let target else { return }
            target.say(words)
            // It was kept (or let go of) while the words were on their way.
            guard target === draft else { return target.isDropped ? () : companion.say("added what you said", for: 1.6) }
            isOpen ? stage.say("heard you") : added("heard you", sheet: nil)
        case .missed(let why):
            voiceDraft = nil
            show(nil)
            guard why != nil, draft != nil else { return }
            isOpen ? stage.say("didn't catch that") : companion.say("didn't catch that", for: 1.6)
        }
    }

    private func show(_ hearing: Hearing?) {
        withAnimation(.easeOut(duration: 0.2)) {
            stage.hearing = hearing
            side.state.hearing = hearing
        }
    }

    // MARK: - The line

    private func open(at point: CGPoint) {
        guard let draft, panel == nil else { panel?.makeKeyAndOrderFront(nil); return }
        draft.pause()
        let stage = ComposerView.Stage()
        let panel = ComposerPanel()
        self.stage = stage
        self.panel = panel
        let view = ComposerView(
            draft: draft, stage: stage,
            onKeep: { [weak self] in self?.keep() },
            onEscape: { [weak self] in self?.takeBack() },
            onDiscard: { [weak self] in self?.discard() },
            onHeight: { [weak self, weak panel] height in
                guard let panel else { return }
                self?.fit(panel, to: height)
            }
        )
        let hosting = NSHostingView(rootView: view)
        hosting.sizingOptions = []
        panel.contentView = hosting
        // Back to reading: the note stays, at the side.
        panel.onResign = { [weak self, weak panel] in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, let panel, self.panel === panel, !panel.isKeyWindow else { return }
                    self.tuck()
                }
            }
        }

        // The drop by the cursor becomes the drop on the line.
        let inset = ComposerLayout.inset, perch = ComposerLayout.perch
        let size = CGSize(width: ComposerLayout.width + inset * 2, height: 34 + inset * 2)
        var topLeft = CGPoint(x: point.x + CompanionLayout.offset.x - perch.x, y: point.y - CompanionLayout.offset.y + perch.y)
        if let bounds = NSScreen.containing(point)?.visibleFrame.insetBy(dx: 10, dy: 10) {
            topLeft.x = min(max(topLeft.x, bounds.minX), bounds.maxX - ComposerLayout.width)
            // Room below for a few lines.
            topLeft.y = min(max(topLeft.y, bounds.minY + 60), bounds.maxY - 20)
        }
        panel.setFrame(NSRect(x: topLeft.x - inset, y: topLeft.y + inset - size.height, width: size.width, height: size.height), display: false)
        side.hide()
        companion.hide(animated: false)
        panel.orderFrontRegardless()
        if keptKeys { panel.makeKey() }
        withAnimation(.spring(response: 0.36, dampingFraction: 0.76)) { stage.open = true }
    }

    /// Put the line away; the note waits at the side.
    func tuck() {
        guard let draft, let center = closeLine() else { return }
        draft.pause()
        draft.hold()
        _ = wait(from: center)
    }

    /// Tiro goes to wait at the side, from where it is. False if there's no note to wait with.
    private func wait(from center: CGPoint?) -> Bool {
        guard let draft, !isOpen else { return false }
        side.show(from: center, count: draft.captures.count, sheet: draft.pictures.last?.preview)
        side.update(count: draft.captures.count, sheet: draft.pictures.last?.preview)
        return true
    }

    /// Fold the line up. Returns where its drop was.
    @discardableResult
    private func closeLine(happily: Bool = false) -> CGPoint? {
        guard let panel else { return nil }
        let stage = stage
        self.panel = nil
        let center = CGPoint(x: panel.frame.minX + ComposerLayout.inset + ComposerLayout.perch.x + ComposerLayout.drop / 2,
                             y: panel.frame.maxY - ComposerLayout.inset - ComposerLayout.perch.y - ComposerLayout.drop / 2)
        if happily { withAnimation(.easeOut(duration: 0.1)) { stage.leaving = true } } else { stage.dropGone = true }
        withAnimation(.spring(response: 0.26, dampingFraction: 0.9)) { stage.open = false }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.24) { MainActor.assumeIsolated { panel.orderOut(nil) } }
        return center
    }

    /// The line keeps its top edge and grows downward, until the screen ends.
    private func fit(_ panel: ComposerPanel, to height: CGFloat) {
        let total = height + ComposerLayout.inset * 2
        guard abs(panel.frame.height - total) > 0.5 else { return }
        var frame = panel.frame
        frame.origin.y = frame.maxY - total
        frame.size.height = total
        if let bounds = panel.screen?.visibleFrame, frame.minY + ComposerLayout.inset < bounds.minY {
            frame.origin.y = bounds.minY - ComposerLayout.inset
        }
        panel.setFrame(frame, display: true)
    }

    func showDetails() { withAnimation(.easeOut(duration: 0.2)) { stage.showsDetails = true } }

    // MARK: - Endings

    /// Return: it's done.
    func keep() {
        guard let draft else { return }
        pressedAgain()
        self.draft = nil
        voice.release()
        draft.finish()
        let preview = (draft.pictures.last { $0.isClip } ?? draft.pictures.last)?.preview
        let center = closeLine(happily: true) ?? (side.isVisible ? side.center : nil)
        side.hide()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) { [weak self] in
            MainActor.assumeIsolated {
                self?.companion.noted(sheet: preview, hint: "noted", from: center.map { CGPoint(x: $0.x - CompanionLayout.drop / 2, y: $0.y + CompanionLayout.drop / 2) })
                self?.onKept?()
            }
        }
    }

    /// Esc: only the last thing. When that was all there was, the note goes with it.
    func takeBack() {
        guard let draft else { return }
        guard let what = draft.takeBack(), !draft.isEmpty else {
            self.draft = nil
            voice.release()
            draft.drop()
            closeLine()
            side.hide()
            companion.hide()
            return
        }
        if isOpen {
            stage.say("took back \(what)")
        } else {
            companion.added(sheet: nil, hint: "took back \(what)")
            side.update(count: draft.captures.count, sheet: draft.pictures.last?.preview)
        }
    }

    /// Shake (or the menu): all of it.
    func discard() {
        guard let draft else { return }
        self.draft = nil
        voice.release()
        letGo = draft.drop() ?? letGo
        closeLine()
        side.hide()
        companion.say("let go of it", for: 1.2)
    }

    /// Changed your mind: the last note let go of, back in the library.
    func bringBack() {
        guard let letGo else { return }
        self.letGo = nil
        keeper.restore(letGo.note, from: letGo.trashed)
        companion.say("back in your library", for: 1.4)
    }

    /// On quit: whatever was gathered stays.
    func flush() {
        guard let draft else { return }
        self.draft = nil
        voice.release()
        draft.isEmpty ? _ = draft.drop() : draft.finish()
    }
}
