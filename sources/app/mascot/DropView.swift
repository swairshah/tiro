import SwiftUI

/// Tiro, drawn: a glossy drop of ink that blinks, looks about, and has a few feelings.
struct DropView: View {
    enum Mood: Equatable { case awake, happy, asleep, wide }

    /// Height of the drop, tip included.
    var size: CGFloat = 28
    var mood: Mood = .awake
    /// Where the eyes look: -1…1 each way.
    var look: CGVector = .zero
    /// Light eyes on ink, or (for a pale surface that is ink itself) the other way round.
    var shadow = true

    @State private var blinking = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var r: CGFloat { size / DropMark.bounds.height }

    var body: some View {
        ZStack {
            BodyShape()
                .fill(LinearGradient(colors: [Color(red: 0.30, green: 0.36, blue: 0.48), Color(red: 0.13, green: 0.16, blue: 0.23)], startPoint: .topLeading, endPoint: .bottomTrailing))
            // Light from above: a soft bloom on the shoulder, and a lit rim.
            Ellipse()
                .fill(.white.opacity(0.34))
                .frame(width: r * 0.62, height: r * 0.34)
                .rotationEffect(.degrees(-42))
                .blur(radius: r * 0.12)
                .offset(x: -r * 0.34, y: -r * 0.26)
                .mask(BodyShape())
            BodyShape()
                .stroke(LinearGradient(colors: [.white.opacity(0.45), .white.opacity(0)], startPoint: .topLeading, endPoint: .center), lineWidth: max(0.6, r * 0.05))
                .mask(BodyShape())
            face
        }
        .frame(width: r * 2, height: size)
        .shadow(color: Theme.slate.opacity(shadow ? 0.28 : 0), radius: r * 0.22, x: 0, y: r * 0.16)
        .task { await blink() }
        .accessibilityHidden(true)
    }

    private var face: some View {
        // The drop's own centre sits below the frame's: the tip takes the room above it.
        let center = CGPoint(x: r - DropMark.bounds.midX * r, y: -DropMark.bounds.minY * r)
        return ZStack {
            ForEach(0..<2, id: \.self) { i in
                let c = DropMark.eyeCenters[i]
                eye
                    .rotationEffect(.radians(DropMark.eyeTilt))
                    .position(x: center.x + (c.x + clamp(look.dx) * 0.13) * r, y: center.y + (c.y + 0.06 + clamp(look.dy) * 0.13) * r)
            }
        }
        .animation(.spring(response: 0.22, dampingFraction: 0.8), value: look)
        .animation(.spring(response: 0.24, dampingFraction: 0.66), value: mood)
    }

    private var eye: some View {
        let open = CGSize(width: DropMark.eyeSize.width * r, height: DropMark.eyeSize.height * r)
        return ZStack {
            switch mood {
            case .awake, .wide:
                Capsule()
                    .fill(.white)
                    .frame(width: open.width * (mood == .wide ? 1.14 : 1), height: open.height * (mood == .wide ? 1.12 : 1))
                    .scaleEffect(y: blinking ? 0.1 : 1)
                    .transition(.opacity)
            case .happy, .asleep:
                EyeArc(up: mood == .happy)
                    .stroke(.white.opacity(mood == .asleep ? 0.85 : 1), style: StrokeStyle(lineWidth: max(1.1, r * 0.13), lineCap: .round))
                    .frame(width: open.width * 1.25, height: open.width * 0.62)
                    .transition(.opacity)
            }
        }
    }

    private func clamp(_ v: CGFloat) -> CGFloat { min(1, max(-1, v)) }

    private func blink() async {
        guard !reduceMotion else { return }
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(Double.random(in: 2.2...5.2)))
            // Now and then, twice.
            for _ in 0..<(Int.random(in: 0..<5) == 0 ? 2 : 1) {
                withAnimation(.easeIn(duration: 0.06)) { blinking = true }
                try? await Task.sleep(for: .milliseconds(95))
                withAnimation(.easeOut(duration: 0.10)) { blinking = false }
                try? await Task.sleep(for: .milliseconds(140))
            }
        }
    }

    struct BodyShape: Shape {
        func path(in rect: CGRect) -> Path { Path(DropMark.path(DropMark.body(), fitting: rect)) }
    }

    private struct EyeArc: Shape {
        let up: Bool
        func path(in rect: CGRect) -> Path {
            Path { p in
                let y = up ? rect.maxY : rect.minY
                p.move(to: CGPoint(x: rect.minX, y: y))
                p.addQuadCurve(to: CGPoint(x: rect.maxX, y: y), control: CGPoint(x: rect.midX, y: up ? rect.minY - rect.height * 0.7 : rect.maxY + rect.height * 0.5))
            }
        }
    }
}

/// Tiro sitting somewhere in a window, watching the pointer. Dozes off when nothing has moved for
/// a while and wakes when it does.
struct WatchingDrop: View {
    var size: CGFloat
    var mood: DropView.Mood = .awake

    @State private var look = CGVector.zero
    @State private var asleep = false
    @State private var lastMoved = Date()
    @State private var last = CGPoint.zero
    private let tick = Timer.publish(every: 0.12, on: .main, in: .common).autoconnect()

    var body: some View {
        DropView(size: size, mood: asleep && mood == .awake ? .asleep : mood, look: look)
            .background(GeometryReader { geo in
                Color.clear.onReceive(tick) { _ in watch(geo.frame(in: .global)) }
            })
    }

    private func watch(_ frame: CGRect) {
        guard let window = NSApp.windows.first(where: { $0.isVisible && $0.isKeyWindow }) else { return }
        let mouse = window.mouseLocationOutsideOfEventStream
        if hypot(mouse.x - last.x, mouse.y - last.y) > 1 {
            last = mouse
            lastMoved = Date()
            if asleep { asleep = false }
        } else if !asleep, Date().timeIntervalSince(lastMoved) > 45 {
            asleep = true
        }
        // Window coordinates are bottom-up; SwiftUI's global space is top-down.
        let height = window.contentView?.bounds.height ?? 0
        let dx = mouse.x - frame.midX, dy = (height - mouse.y) - frame.midY
        let next = CGVector(dx: max(-1, min(1, dx / 220)), dy: max(-1, min(1, dy / 180)))
        if abs(next.dx - look.dx) + abs(next.dy - look.dy) > 0.04 { look = next }
    }
}
