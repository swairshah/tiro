import AppKit
import SwiftUI
import TiroCore

/// Tiro, holding a note that's still being taken: it waits at the side of whichever screen you're
/// on, drifting along the edge to stay near. Click it to write.
@MainActor
final class SideDrop {
    @MainActor
    final class State: ObservableObject {
        @Published var visible = false
        @Published var count = 0
        @Published var sheet: NSImage?
        @Published var look = CGVector.zero
        /// Goes up to make it hop.
        @Published var hop = 0
        @Published var resting = false
        @Published var hovering = false
        /// Being talked to, through Hearsay.
        @Published var hearing: Hearing?
    }

    let state = State()
    var onClick: ((CGPoint) -> Void)?
    private var panel: SidePanel?
    private var timer: Timer?
    private var position = CGPoint.zero
    private var screen: NSScreen?
    private var movedAt: CFTimeInterval = 0
    private var lastTick: CFTimeInterval = 0
    private var lastMouse = CGPoint.zero

    static let size = CGSize(width: 92, height: 92)
    /// The middle of the drop from the screen's edge: clear of the scroll bar.
    private let margin: CGFloat = 34
    /// This near, it holds still to be clicked.
    private let reach: CGFloat = 130

    var isVisible: Bool { state.visible }
    /// The middle of the drop, in screen coordinates.
    var center: CGPoint { CGPoint(x: position.x + Self.size.width / 2, y: position.y + Self.size.height / 2) }

    /// `from`: where the drop is now, to walk to the side from (its middle, in screen coordinates).
    func show(from: CGPoint?, count: Int, sheet: NSImage?) {
        state.count = count
        state.sheet = sheet
        guard !state.visible else { return }
        let panel = panel ?? SidePanel(state: state, onClick: { [weak self] in
            guard let self else { return }
            self.onClick?(self.center)
        })
        self.panel = panel
        let mouse = NSEvent.mouseLocation
        screen = NSScreen.containing(from ?? mouse)
        position = from.map { CGPoint(x: $0.x - Self.size.width / 2, y: $0.y - Self.size.height / 2) } ?? hidden(target(for: mouse))
        panel.setFrameOrigin(position)
        panel.orderFrontRegardless()
        movedAt = CACurrentMediaTime()
        state.resting = false
        state.visible = true
        start()
    }

    func update(count: Int, sheet: NSImage?) {
        if count > state.count { state.hop += 1 }
        state.count = count
        state.sheet = sheet
        movedAt = CACurrentMediaTime()
        state.resting = false
    }

    func hide() {
        guard state.visible else { return }
        state.visible = false
        stop()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            MainActor.assumeIsolated { if self?.state.visible == false { self?.panel?.orderOut(nil) } }
        }
    }

    private func start() {
        guard timer == nil else { return }
        lastTick = CACurrentMediaTime()
        // Unhurried: it's keeping out of the way, not chasing the cursor.
        let t = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func tick() {
        let now = CACurrentMediaTime(), dt = min(now - lastTick, 0.05)
        lastTick = now
        let mouse = NSEvent.mouseLocation
        if hypot(mouse.x - lastMouse.x, mouse.y - lastMouse.y) > 1 {
            lastMouse = mouse
            movedAt = now
            if state.resting { state.resting = false }
        } else if !state.resting, now - movedAt > 2.5 {
            state.resting = true
        }
        if let here = NSScreen.containing(mouse), here.displayID != screen?.displayID {
            // Another screen: leave this one and slide in from that one's edge.
            screen = here
            position = hidden(target(for: mouse))
        }
        let distance = hypot(mouse.x - center.x, mouse.y - center.y)
        var target = target(for: mouse)
        // Held still within reach, once it's at the side.
        if distance < reach, abs(target.x - position.x) < 4 { target.y = position.y }
        position.x += (target.x - position.x) * (1 - exp(-dt * 7))
        position.y += (target.y - position.y) * (1 - exp(-dt * 2.6))
        if let panel, abs(position.x - panel.frame.minX) > 0.1 || abs(position.y - panel.frame.minY) > 0.1 { panel.setFrameOrigin(position) }
        let look = CGVector(dx: max(-1, min(1, (mouse.x - center.x) / 260)), dy: max(-1, min(1, (center.y - mouse.y) / 200)))
        if abs(look.dx - state.look.dx) + abs(look.dy - state.look.dy) > 0.06 { state.look = look }
    }

    private func target(for mouse: CGPoint) -> CGPoint {
        let f = (screen ?? NSScreen.main)?.visibleFrame ?? .zero
        let y = min(max(mouse.y, f.minY + 70), f.maxY - 70)
        return CGPoint(x: f.maxX - margin - Self.size.width / 2, y: y - Self.size.height / 2)
    }

    private func hidden(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x + margin + 30, y: p.y) }
}

/// On every Space, over full-screen apps, and only as solid to the mouse as the drop itself.
private final class SidePanel: NSPanel {
    init(state: SideDrop.State, onClick: @escaping () -> Void) {
        super.init(contentRect: NSRect(origin: .zero, size: SideDrop.size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isFloatingPanel = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        sharingType = Debug.capturable ? .readOnly : .none
        title = "Tiro waiting"
        let hosting = FirstClickView(rootView: SideDropView(state: state, onClick: onClick))
        hosting.sizingOptions = []
        contentView = hosting
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// The first click counts, though some other app is in front.
    private final class FirstClickView: NSHostingView<SideDropView> {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }
}

struct SideDropView: View {
    @ObservedObject var state: SideDrop.State
    let onClick: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var lifted = false

    var body: some View {
        ZStack {
            if state.visible {
                Button(action: onClick) {
                    ZStack {
                        if let sheet = state.sheet {
                            ForEach(0..<min(3, max(1, state.count)), id: \.self) { i in
                                Image(nsImage: sheet)
                                    .resizable()
                                    .interpolation(.high)
                                    .aspectRatio(contentMode: .fill)
                                    .frame(width: 30, height: 20)
                                    .sheet(radius: 3, edge: 1.25, lift: 0.3)
                                    .rotationEffect(.degrees([-7, 6, -14][i]))
                                    .offset(x: CGFloat([-9, -6, -12][i]), y: CGFloat([13, 15, 11][i]))
                                    .zIndex(Double(-i))
                            }
                        }
                        if let hearing = state.hearing {
                            Hark(hearing: hearing).transition(.opacity)
                        }
                        DropView(size: 28, mood: lifted ? .happy : (state.hearing == .listening ? .wide : .awake), look: state.look)
                        if state.count > 1 {
                            Text("\(state.count)")
                                .font(.system(size: 9.5, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(Ink.well)
                                .frame(minWidth: 15, minHeight: 15)
                                .background(Circle().fill(Ink.card).shadow(color: .black.opacity(0.2), radius: 1.5, y: 0.5))
                                .offset(x: 13, y: -9)
                                .contentTransition(.numericText())
                        }
                    }
                    .frame(width: 56, height: 56)
                    .contentShape(Circle())
                }
                .buttonStyle(Press())
                .scaleEffect(state.hovering ? 1.12 : 1)
                .offset(y: lifted ? -7 : 0)
                .opacity(state.resting && !state.hovering && state.hearing == nil ? 0.55 : 1)
                .onHover { state.hovering = $0 }
                .help(help)
                .accessibilityLabel(help)
                .transition(.scale(scale: 0.3).combined(with: .opacity))
            }
        }
        .frame(width: SideDrop.size.width, height: SideDrop.size.height)
        .animation(.spring(response: 0.28, dampingFraction: 0.62), value: state.visible)
        .animation(.spring(response: 0.26, dampingFraction: 0.6), value: state.hovering)
        .animation(.easeInOut(duration: 0.5), value: state.resting)
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: state.count)
        .onChange(of: state.hop) {
            guard !reduceMotion else { return }
            withAnimation(.spring(response: 0.18, dampingFraction: 0.6)) { lifted = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) { withAnimation(.spring(response: 0.3, dampingFraction: 0.5)) { lifted = false } }
        }
    }

    private var help: String {
        if let hearing = state.hearing { return hearing == .listening ? "Listening: let go of Right Option when you're done." : "Writing down what you said." }
        return "Holding a note" + (state.count > 1 ? " with \(state.count) things" : "") + ". Press the keys twice to save, click to write, shake to let go of it."
    }
}

/// Rings going out from the drop while it listens; one, slowly breathing, while the words are written down.
private struct Hark: View {
    let hearing: Hearing
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            ZStack {
                if hearing == .listening {
                    ForEach(0..<2, id: \.self) { i in
                        let phase = (t / 1.3 + Double(i) / 2).truncatingRemainder(dividingBy: 1)
                        Circle()
                            .strokeBorder(Ink.well.opacity(0.45 * (1 - phase)), lineWidth: 1.4)
                            .frame(width: 30 + 26 * phase, height: 30 + 26 * phase)
                    }
                } else {
                    Circle()
                        .strokeBorder(Ink.well.opacity(0.18 + 0.14 * sin(t * 3.2)), lineWidth: 1.4)
                        .frame(width: 40, height: 40)
                }
            }
            .offset(y: 2)
        }
        .allowsHitTesting(false)
    }
}
