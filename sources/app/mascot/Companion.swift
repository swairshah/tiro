import AppKit
import SwiftUI

/// What Tiro is doing by the cursor. Nothing, most of the time: it only shows itself while there
/// is something to say.
@MainActor
final class CompanionState: ObservableObject {
    enum Phase: Equatable {
        case hidden
        /// The keys are down: let go for a note about `place`.
        case ready
        /// Aiming a clip.
        case clipping
        /// A note was just saved: it carries the sheet a moment, then drinks it up.
        case carrying
        case drinking
    }

    @Published var phase: Phase = .hidden
    @Published var place: String?
    @Published var icon: NSImage?
    @Published var hint: String?
    /// Words just said into the note, shown a moment so you see they landed.
    @Published var words: String?
    @Published var sheet: NSImage?
    /// Where it's being pulled, for the eyes and the lean.
    @Published var motion = CGVector.zero
}

enum CompanionLayout {
    static let panel = CGSize(width: 330, height: 170)
    static let inset: CGFloat = 30
    static let drop: CGFloat = 30
    /// From the cursor's hot spot to the drop's top-left corner.
    static let offset = CGPoint(x: 13, y: 15)
}

/// Click-through, always on top, never in a picture of the screen.
final class CompanionPanel: NSPanel {
    init(state: CompanionState) {
        super.init(contentRect: NSRect(origin: .zero, size: CompanionLayout.panel), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        isFloatingPanel = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle, .transient]
        sharingType = Debug.capturable ? .readOnly : .none
        setAccessibilityElement(false)
        let hosting = NSHostingView(rootView: CompanionView(state: state))
        hosting.sizingOptions = []
        contentView = hosting
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

struct CompanionView: View {
    @ObservedObject var state: CompanionState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .topLeading) {
            if state.phase != .hidden {
                HStack(alignment: .top, spacing: 6) {
                    drop
                    VStack(alignment: .leading, spacing: 5) {
                        if state.phase == .ready, let place = state.place { PlaceLabel(icon: state.icon, text: place).transition(label) }
                        if let words = state.words {
                            WordsLabel(words: words, hint: state.hint).transition(.scale(scale: 0.6, anchor: .topLeading).combined(with: .opacity))
                        } else if let hint = state.hint {
                            HintLabel(text: hint).transition(label)
                        }
                    }
                    // Under the sheet it's carrying, else beside the drop.
                    .padding(.top, carrying ? 62 : 8)
                    .padding(.leading, carrying ? -16 : 0)
                }
                .transition(.scale(scale: 0.2, anchor: .topLeading).combined(with: .opacity))
            }
        }
        .padding(CompanionLayout.inset)
        .frame(width: CompanionLayout.panel.width, height: CompanionLayout.panel.height, alignment: .topLeading)
        .animation(.spring(response: 0.28, dampingFraction: 0.62), value: state.phase)
        .animation(.spring(response: 0.28, dampingFraction: 0.8), value: state.place)
        .animation(.easeOut(duration: 0.18), value: state.hint)
        .animation(.spring(response: 0.34, dampingFraction: 0.82), value: state.words)
    }

    private var carrying: Bool { state.sheet != nil && (state.phase == .carrying || state.phase == .drinking) }

    private var label: AnyTransition { .offset(x: -8).combined(with: .opacity) }

    private var drop: some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: reduceMotion)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            let lean = max(-16, min(16, state.motion.dx * 14))
            let stretch = min(0.12, hypot(state.motion.dx, state.motion.dy) * 0.08)
            ZStack(alignment: .topLeading) {
                if let sheet = state.sheet, state.phase == .carrying || state.phase == .drinking {
                    let drinking = state.phase == .drinking
                    Image(nsImage: sheet)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fill)
                        .frame(width: 46, height: 31)
                        .sheet(radius: 4, edge: 1.5, lift: 0.5)
                        .rotationEffect(.degrees(-6 + lean * 0.5), anchor: .topLeading)
                        .offset(x: 17, y: 22)
                        .scaleEffect(drinking ? 0.06 : 1, anchor: UnitPoint(x: 0.16, y: 0.3))
                        .opacity(drinking ? 0 : 1)
                        .transition(.scale(scale: 0.4, anchor: .topLeading).combined(with: .opacity))
                }
                DropView(size: CompanionLayout.drop, mood: mood, look: state.motion)
                    .scaleEffect(x: 1 - stretch * 0.6, y: 1 + stretch, anchor: .center)
                    .scaleEffect(state.phase == .drinking ? 1.16 : 1)
                    .rotationEffect(.degrees(lean), anchor: .topLeading)
                    .offset(y: reduceMotion ? 0 : sin(t * 3.1) * 1.3)
            }
        }
        .frame(width: CompanionLayout.drop, height: CompanionLayout.drop, alignment: .topLeading)
    }

    private var mood: DropView.Mood {
        switch state.phase {
        case .carrying, .drinking: return .happy
        case .clipping: return .wide
        default: return .awake
        }
    }
}

/// What a note taken now would be about.
private struct PlaceLabel: View {
    let icon: NSImage?
    let text: String

    var body: some View {
        HStack(spacing: 5) {
            if let icon { Image(nsImage: icon).resizable().frame(width: 14, height: 14) }
            Text(text).font(Theme.font(11.5, weight: .medium)).foregroundStyle(Theme.text).lineLimit(1).contentTransition(.opacity)
        }
        .padding(.leading, icon == nil ? 9 : 6)
        .padding(.trailing, 9)
        .padding(.vertical, 4)
        .frame(maxWidth: 200, alignment: .leading)
        .fixedSize()
        .pill()
    }
}

private struct HintLabel: View {
    let text: String

    var body: some View {
        Text(text)
            .font(Theme.font(11.5, weight: .medium))
            .foregroundStyle(Theme.text)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .pill()
    }
}

/// What was said, a few lines of it, with the hint beneath.
private struct WordsLabel: View {
    let words: String
    let hint: String?
    private let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(words)
                .font(Theme.font(12, weight: .medium))
                .foregroundStyle(Theme.text)
                .lineLimit(4)
                .truncationMode(.tail)
                .frame(maxWidth: 220, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            if let hint {
                Text(hint).font(Theme.font(10.5, weight: .medium)).foregroundStyle(Theme.muted).lineLimit(1).fixedSize()
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .background(shape.fill(Theme.pillFill))
        .glassEffect(.regular, in: shape)
        .overlay(shape.strokeBorder(Theme.hairlineStrong, lineWidth: 0.5))
        .background(CardShadow(shape: shape, lift: 0.35))
    }
}

private extension View {
    /// Translucent plate so it reads over anything on screen.
    func pill() -> some View {
        background(Capsule().fill(Theme.pillFill))
            .glassEffect(.regular, in: Capsule())
            .overlay(Capsule().strokeBorder(Theme.hairlineStrong, lineWidth: 0.5))
            .background(CardShadow(shape: Capsule(), lift: 0.35))
    }
}

/// Runs the companion: shows it, moves it after the cursor with a soft spring, and puts it away.
/// The timer only runs while it's on screen.
@MainActor
final class Companion {
    let state = CompanionState()
    private lazy var panel = CompanionPanel(state: state)
    private var timer: Timer?
    private var position = CGPoint.zero
    private var lastTick: CFTimeInterval = 0
    private var generation = 0
    private let stiffness = 17.0

    var isVisible: Bool { state.phase != .hidden }

    func ready(place: String, icon: NSImage?) {
        begin(at: nil)
        state.place = place
        state.icon = icon
        state.hint = nil
        state.sheet = nil
        state.phase = .ready
    }

    func relabel(place: String, icon: NSImage?) {
        guard state.phase == .ready else { return }
        if state.icon !== icon { state.icon = icon }
        if state.place != place { state.place = place }
    }

    func clipping() {
        begin(at: nil)
        state.place = nil
        state.hint = nil
        state.phase = .clipping
    }

    /// A note was saved. `from` is where the drop was sitting (AppKit coordinates, its top-left).
    func noted(sheet: NSImage?, hint: String, from: CGPoint?) {
        begin(at: from)
        let mine = generation
        state.place = nil
        state.sheet = sheet
        state.hint = hint
        state.phase = .carrying
        after(0.75, mine) { $0.state.phase = .drinking }
        after(1.05, mine) { $0.state.hint = nil }
        after(1.25, mine) { $0.hide() }
    }

    /// Something was added to a note that's still being taken: shows it a moment, then goes back
    /// to waiting (see `handsOver`).
    func added(sheet: NSImage?, hint: String) {
        begin(at: nil)
        let mine = generation
        state.place = nil
        state.sheet = sheet
        state.hint = hint
        state.phase = .carrying
        after(1.5, mine) { $0.state.phase = .drinking }
        after(1.75, mine) { $0.hide() }
    }

    /// Words were just said into a note: they show a moment, a few lines of them, then fold down
    /// to the hint before it goes back to waiting.
    func heard(_ words: String, hint: String) {
        begin(at: nil)
        let mine = generation
        state.place = nil
        state.sheet = nil
        state.hint = hint
        state.words = words
        state.phase = .carrying
        after(3.2, mine) { $0.state.words = nil }
        after(4.4, mine) { $0.hide() }
    }

    /// Asked whenever the companion is about to go, with where its drop is: true if something
    /// else takes over from there.
    var handsOver: ((CGPoint) -> Bool)?

    /// A word by the cursor ("needs Accessibility"), with the drop.
    func say(_ hint: String, for seconds: TimeInterval = 2.2) {
        begin(at: nil)
        let mine = generation
        state.place = nil
        state.sheet = nil
        state.hint = hint
        state.phase = .clipping
        after(seconds, mine) { $0.hide() }
    }

    func hide(animated: Bool = true) {
        generation += 1
        guard isVisible else { return }
        let center = CGPoint(x: panel.frame.minX + CompanionLayout.inset + CompanionLayout.drop / 2,
                             y: panel.frame.maxY - CompanionLayout.inset - CompanionLayout.drop / 2)
        let animated = animated && !(handsOver?(center) ?? false)
        state.hint = nil
        state.words = nil
        state.phase = .hidden
        let mine = generation
        after(animated ? 0.35 : 0, mine) {
            $0.stopFollowing()
            $0.panel.orderOut(nil)
            $0.state.sheet = nil
        }
    }

    private func after(_ seconds: TimeInterval, _ mine: Int, _ run: @escaping @MainActor (Companion) -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.generation == mine else { return }
                run(self)
            }
        }
    }

    private func begin(at dropTopLeft: CGPoint?) {
        generation += 1
        state.words = nil
        if let p = dropTopLeft {
            position = CGPoint(x: p.x - CompanionLayout.inset, y: p.y + CompanionLayout.inset - CompanionLayout.panel.height)
        } else if timer == nil {
            position = target(for: NSEvent.mouseLocation)
        }
        panel.setFrameOrigin(position)
        panel.orderFrontRegardless()
        startFollowing()
    }

    private func startFollowing() {
        guard timer == nil else { return }
        lastTick = CACurrentMediaTime()
        let t = Timer(timeInterval: 1 / 120, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func stopFollowing() {
        timer?.invalidate()
        timer = nil
        state.motion = .zero
    }

    private func tick() {
        let now = CACurrentMediaTime()
        let dt = min(now - lastTick, 0.05)
        lastTick = now
        let target = target(for: NSEvent.mouseLocation)
        let a = 1 - exp(-dt * stiffness)
        let pull = CGVector(dx: target.x - position.x, dy: target.y - position.y)
        position.x += pull.dx * a
        position.y += pull.dy * a
        if abs(position.x - panel.frame.minX) > 0.05 || abs(position.y - panel.frame.minY) > 0.05 { panel.setFrameOrigin(position) }
        // The eyes go to the cursor when it rests, and ahead when it moves.
        let next = CGVector(dx: pull.dx / 60 - 0.25, dy: -pull.dy / 60 - 0.3)
        if abs(next.dx - state.motion.dx) + abs(next.dy - state.motion.dy) > 0.03 { state.motion = next }
    }

    private func target(for mouse: CGPoint) -> CGPoint {
        var topLeft = CGPoint(x: mouse.x + CompanionLayout.offset.x, y: mouse.y - CompanionLayout.offset.y)
        if let f = NSScreen.containing(mouse)?.visibleFrame {
            if topLeft.x + 150 > f.maxX { topLeft.x = mouse.x - CompanionLayout.offset.x - 150 }
            if topLeft.y - 90 < f.minY { topLeft.y = mouse.y + CompanionLayout.offset.y + 60 }
        }
        return CGPoint(x: topLeft.x - CompanionLayout.inset, y: topLeft.y + CompanionLayout.inset - CompanionLayout.panel.height)
    }
}
