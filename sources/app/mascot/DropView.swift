import Combine
@preconcurrency import CoreGraphics
import SwiftUI

/// Tiro, drawn: a small, bright stubby vintage pencil that leans with motion, perks up when
/// listening or clipping, and settles gently when resting.
struct DropView: View {
    enum Mood: Equatable { case awake, happy, asleep, wide }

    /// Outer box size; the pencil sits slightly smaller and lighter inside it.
    var size: CGFloat = 28
    var mood: Mood = .awake
    /// Where the pointer or motion is pulling: -1…1 each way.
    var look: CGVector = .zero
    var shadow = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    // Bright, lively vintage pencil palette
    private static let yellowHighlight = Color(red: 1.00, green: 0.89, blue: 0.45)
    private static let yellowBody = Color(red: 0.99, green: 0.77, blue: 0.16)
    private static let yellowShade = Color(red: 0.91, green: 0.62, blue: 0.06)
    private static let eraserCoral = Color(red: 0.94, green: 0.36, blue: 0.26)
    private static let ferruleCream = Color(red: 0.99, green: 0.96, blue: 0.89)
    private static let woodBirch = Color(red: 0.99, green: 0.92, blue: 0.78)
    private static let outline = Color(red: 0.25, green: 0.15, blue: 0.09)

    private var tiltDegrees: Double {
        if reduceMotion { return 0 }
        let base: Double
        switch mood {
        case .awake: base = 0
        case .wide: base = -7
        case .happy: base = -11
        case .asleep: base = 12
        }
        return base + Double(clamp(look.dx)) * 5.0
    }

    private var scaleFactor: CGFloat {
        switch mood {
        case .wide: return 1.08
        case .happy: return 1.06
        case .asleep: return 0.96
        case .awake: return 1.0
        }
    }

    var body: some View {
        let visual = size * 0.78
        let stroke = max(0.85, visual * 0.044)
        ZStack {
            PartShape(path: DropMark.barrel()).fill(Self.yellowBody)
            PartShape(path: DropMark.barrelHighlight()).fill(Self.yellowHighlight)
            PartShape(path: DropMark.barrelShade()).fill(Self.yellowShade)
            PartShape(path: DropMark.ferrule()).fill(Self.ferruleCream)
            PartShape(path: DropMark.eraser()).fill(Self.eraserCoral)
            PartShape(path: DropMark.woodCone()).fill(Self.woodBirch)
            PartShape(path: DropMark.graphite()).fill(Self.outline)

            PartShape(path: DropMark.detailLines())
                .stroke(Self.outline.opacity(0.85), style: StrokeStyle(lineWidth: stroke * 0.8, lineCap: .round, lineJoin: .round))
            BodyShape()
                .stroke(Self.outline, style: StrokeStyle(lineWidth: stroke, lineCap: .round, lineJoin: .round))
        }
        .padding(stroke * 0.6)
        .frame(width: visual, height: visual)
        .frame(width: size, height: size)
        .scaleEffect(scaleFactor)
        .rotationEffect(.degrees(tiltDegrees), anchor: .bottomLeading)
        .opacity(mood == .asleep ? 0.84 : 1)
        .shadow(color: Self.outline.opacity(shadow ? 0.16 : 0), radius: visual * 0.12, x: 0, y: visual * 0.08)
        .animation(.spring(response: 0.24, dampingFraction: 0.72), value: mood)
        .animation(.spring(response: 0.22, dampingFraction: 0.82), value: look)
        .accessibilityHidden(true)
    }

    private func clamp(_ v: CGFloat) -> CGFloat { min(1, max(-1, v)) }

    struct BodyShape: Shape {
        func path(in rect: CGRect) -> Path { Path(DropMark.path(DropMark.body(), fitting: rect)) }
    }

    private struct PartShape: Shape {
        let path: CGPath
        func path(in rect: CGRect) -> Path { Path(DropMark.path(path, fitting: rect)) }
    }
}

/// Tiro sitting somewhere in a window, watching the pointer. Settles down when nothing has moved
/// for a while and perks up when it does.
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
