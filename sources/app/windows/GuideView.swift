import SwiftUI
import TiroCore

// The welcome guide: who Tiro is and what macOS has to allow, then one small looping picture per
// gesture. Every scene is a function of time alone, so a loop always plays the same way.

enum Guide {
    static let stage = CGSize(width: 440, height: 214)

    static func ramp(_ t: Double, _ a: Double, _ b: Double) -> Double { min(1, max(0, (t - a) / (b - a))) }
    static func ease(_ p: Double) -> Double { p < 0.5 ? 4 * p * p * p : 1 - pow(-2 * p + 2, 3) / 2 }
    /// Out, with a hair of overshoot.
    static func pop(_ p: Double) -> Double { p <= 0 ? 0 : (p >= 1 ? 1 : 1 + 2.4 * pow(p - 1, 3) + 1.4 * pow(p - 1, 2)) }
    static func mix(_ a: CGFloat, _ b: CGFloat, _ p: Double) -> CGFloat { a + (b - a) * p }

    /// Points in time, eased between.
    static func track(_ t: Double, _ keys: [(Double, CGFloat, CGFloat)]) -> CGPoint {
        guard let i = keys.firstIndex(where: { $0.0 > t }) else { return CGPoint(x: keys.last!.1, y: keys.last!.2) }
        guard i > 0 else { return CGPoint(x: keys[0].1, y: keys[0].2) }
        let a = keys[i - 1], b = keys[i], p = ease((t - a.0) / (b.0 - a.0))
        return CGPoint(x: mix(a.1, b.1, p), y: mix(a.2, b.2, p))
    }
}

struct GuideView: View {
    @ObservedObject var model: SettingsModel
    let close: () -> Void
    @State private var page: Int

    init(model: SettingsModel, page: Int = 0, close: @escaping () -> Void) {
        self.model = model
        self.close = close
        _page = State(initialValue: page)
    }

    static let size = CGSize(width: 520, height: 500)
    private let pages = 4
    private let tick = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                IconButton(symbol: "xmark", help: "Close", size: 24, glyph: 10, tint: Ink.faint, action: close)
            }
            .padding([.top, .horizontal], 16)
            Group {
                switch page {
                case 0: welcome
                case 1: step(.note, "Take a note", Preferences.shared.chord.names, "press together on whatever you're reading, let go, write a line. press again to add more, twice to save. tiro notes the page, the time and a picture.")
                case 2: step(.clip, "Clip a piece", Preferences.shared.chord.names + ["drag"], "hold the keys and drag around something. the note opens with it.")
                default: step(.find, "Find it again", ["menu bar", "Open Tiro"], "by day on the calendar, or by any word you wrote, selected, or saw on the page.")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .id(page)
            .transition(.opacity)
            footer.padding(.horizontal, 26).padding(.bottom, 22)
        }
        .onReceive(tick) { _ in model.refresh() }
        .focusable()
        .focusEffectDisabled()
        .onKeyPress(.rightArrow) { go(1); return .handled }
        .onKeyPress(.leftArrow) { go(-1); return .handled }
        .onKeyPress(.return) { page == pages - 1 ? close() : go(1); return .handled }
    }

    private func go(_ by: Int) { withAnimation(.easeOut(duration: 0.2)) { page = min(pages - 1, max(0, page + by)) } }

    private var welcome: some View {
        VStack(spacing: 0) {
            WatchingDrop(size: 72, mood: Permission.allCases.allSatisfy(model.granted.contains) ? .happy : .awake)
            Text("Tiro").font(.system(size: 26, weight: .semibold)).tracking(-0.5).foregroundStyle(Ink.primary).padding(.top, 14)
            Text("a little scribe by your cursor.\nit notes what you read, and where.")
                .font(.system(size: 14)).lineSpacing(2).multilineTextAlignment(.center).foregroundStyle(Ink.secondary).padding(.top, 5)
            VStack(alignment: .leading, spacing: 14) {
                Text("First, let it see what you're reading").font(.system(size: 12, weight: .medium)).foregroundStyle(Ink.faint)
                ForEach(Permission.allCases) { permission in
                    HStack(spacing: 12) {
                        RowText(title: permission.title, detail: permission.why)
                        Spacer(minLength: 8)
                        PermissionState(granted: model.granted.contains(permission)) { model.allow(permission) }
                    }
                }
                Text(Permission.allCases.allSatisfy(model.granted.contains)
                     ? "all set. it lives in the menu bar; nothing leaves your mac."
                     : "after allowing screen recording, quit tiro from the menu bar and open it again.")
                    .font(.system(size: 12)).foregroundStyle(Ink.faint)
            }
            .frame(width: 366, alignment: .leading)
            .padding(.top, 26)
        }
    }

    private func step(_ scene: GuideScene, _ name: String, _ keys: [String], _ line: String) -> some View {
        VStack(spacing: 0) {
            GuideSceneView(scene: scene)
            Text(name).font(.system(size: 19, weight: .semibold)).tracking(-0.25).foregroundStyle(Ink.primary).padding(.top, 12)
            KeyChips(keys: keys).padding(.top, 9)
            Text(line).font(.system(size: 13.5)).lineSpacing(2).multilineTextAlignment(.center).foregroundStyle(Ink.secondary)
                .frame(maxWidth: 370).fixedSize(horizontal: false, vertical: true).padding(.top, 10)
            Spacer(minLength: 0)
        }
    }

    private var footer: some View {
        ZStack {
            HStack(spacing: 6) {
                ForEach(0..<pages, id: \.self) { i in
                    Capsule().fill(i == page ? Ink.primary : Color(white: 0.83)).frame(width: i == page ? 18 : 5, height: 5)
                        .contentShape(Rectangle().inset(by: -5))
                        .onTapGesture { withAnimation(.easeOut(duration: 0.2)) { page = i } }
                }
            }
            .animation(.spring(response: 0.32, dampingFraction: 0.8), value: page)
            HStack {
                if page > 0 { QuietButton(title: "Back") { go(-1) } }
                Spacer()
                InkButton(title: page == 0 ? "Show me" : (page == pages - 1 ? "Done" : "Next")) { page == pages - 1 ? close() : go(1) }
            }
        }
    }
}

struct GuideScene {
    let duration: Double
    let view: (Double) -> AnyView

    /// A bit of a page to read.
    private static func reading(selected: Double = 0) -> some View {
        ZStack(alignment: .topLeading) {
            Capsule().fill(Color(white: 0.87)).frame(width: 130, height: 9).offset(x: 46, y: 34)
            ForEach(0..<6, id: \.self) { i in
                Capsule().fill(Ink.fill).frame(width: [190, 176, 196, 150, 186, 110][i], height: 7).offset(x: 46, y: 60 + CGFloat(i) * 17)
            }
            RoundedRectangle(cornerRadius: 3).fill(Ink.accent.opacity(0.22)).frame(width: 196 * selected, height: 15).offset(x: 44, y: 90)
        }
    }

    private static func cursor(_ p: CGPoint, down: Bool = false) -> some View {
        CursorShape().fill(Ink.primary)
            .overlay(CursorShape().stroke(.white, style: StrokeStyle(lineWidth: 1.8, lineJoin: .round)))
            .overlay(CursorShape().fill(Ink.primary))
            .frame(width: 26, height: 26)
            .scaleEffect(down ? 0.86 : 1, anchor: UnitPoint(x: 0.12, y: 0.12))
            .shadow(color: .black.opacity(0.26), radius: 1.5, x: 0, y: 2)
            .offset(x: p.x - 3, y: p.y - 3)
    }

    private static func stage<V: View>(@ViewBuilder _ content: () -> V) -> AnyView {
        AnyView(ZStack(alignment: .topLeading) { content() }.frame(width: Guide.stage.width, height: Guide.stage.height, alignment: .topLeading))
    }

    /// Select a line, press the keys: the drop appears, and a line to write on unrolls from it.
    static let note = GuideScene(duration: 7) { t in
        let c = Guide.track(t, [(0, 320, 170), (0.7, 46, 98), (1.5, 242, 98), (2.1, 242, 98), (2.6, 236, 46), (9, 236, 46)])
        let selected = Guide.ease(Guide.ramp(t, 0.75, 1.5))
        let drop = Guide.pop(Guide.ramp(t, 2.6, 2.9)), open = Guide.pop(Guide.ramp(t, 3.2, 3.6)), gone = Guide.ramp(t, 5.9, 6.15)
        let words = "come back to this"
        let typed = String(words.prefix(max(0, Int((t - 3.9) / 0.075))))
        let at = CGPoint(x: 254, y: 60)
        return stage {
            reading(selected: selected)
            HStack(spacing: 6) {
                Text(typed + (t.truncatingRemainder(dividingBy: 1) < 0.5 ? "|" : " ")).font(.system(size: 12.5)).foregroundStyle(Ink.primary)
                Spacer(minLength: 0)
                Image(systemName: "quote.opening").font(.system(size: 8, weight: .bold)).foregroundStyle(Ink.faint)
            }
            .padding(.leading, 24)
            .padding(.trailing, 10)
            .frame(width: 168, height: 28)
            .background(Capsule().fill(.white).shadow(color: .black.opacity(0.16), radius: 8, y: 5).shadow(color: .black.opacity(0.08), radius: 1.5, y: 1))
            .scaleEffect(open * (1 - gone), anchor: UnitPoint(x: 0.02, y: 0.3))
            .opacity(open)
            .offset(x: at.x + 9, y: at.y)
            cursor(c)
            DropView(size: 30, mood: gone > 0 ? .happy : .awake, look: CGVector(dx: open > 0.5 ? Double(typed.count) / 9 - 0.8 : -0.6, dy: open > 0.5 ? 0.9 : -0.5))
                .scaleEffect(drop)
                .opacity(drop > 0 ? 1 : 0)
                .offset(x: at.x, y: at.y - 4 - CGFloat(gone > 0 ? sin(Guide.ramp(t, 5.9, 6.5) * .pi) * 8 : 0))
        }
    }

    /// Drag around something and it comes away as a sheet.
    static let clip = GuideScene(duration: 5.4) { t in
        let box = CGRect(x: 60, y: 46, width: 150, height: 100)
        let c = Guide.track(t, [(0, 300, 160), (0.9, box.minX, box.minY), (1.3, box.minX, box.minY), (2.2, box.maxX, box.maxY), (2.6, box.maxX, box.maxY), (3.4, 300, 84), (9, 300, 84)])
        let dragging = t > 1.3 && t < 2.3, taken = Guide.ease(Guide.ramp(t, 2.3, 3.2))
        let size = CGSize(width: Guide.mix(box.width, 84, taken), height: Guide.mix(box.height, 56, taken))
        return stage {
            RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Ink.fill).frame(width: 138, height: 88)
                .overlay(Image(systemName: "chart.xyaxis.line").font(.system(size: 30, weight: .light)).foregroundStyle(Ink.faint))
                .offset(x: 66, y: 52)
            Capsule().fill(Ink.fill).frame(width: 138, height: 7).offset(x: 66, y: 160)
            Capsule().fill(Ink.fill).frame(width: 96, height: 7).offset(x: 66, y: 176)
            if dragging || (t >= 2.2 && t < 2.5) {
                RoundedRectangle(cornerRadius: 5).strokeBorder(.white, lineWidth: 2)
                    .background(RoundedRectangle(cornerRadius: 5).strokeBorder(.black.opacity(0.4), lineWidth: 1).padding(-0.5))
                    .frame(width: max(1, c.x - box.minX), height: max(1, c.y - box.minY))
                    .offset(x: box.minX, y: box.minY)
                    .opacity(1 - Guide.ramp(t, 2.25, 2.45))
            }
            if t >= 2.3 {
                RoundedRectangle(cornerRadius: 7).fill(Ink.fill)
                    .overlay(Image(systemName: "chart.xyaxis.line").font(.system(size: 30 - 12 * taken, weight: .light)).foregroundStyle(Ink.faint))
                    .frame(width: size.width, height: size.height)
                    .sheet(radius: 7)
                    .rotationEffect(.degrees(-5 * taken), anchor: .topLeading)
                    .offset(x: Guide.mix(box.minX, c.x + 32, taken), y: Guide.mix(box.minY, c.y + 36, taken))
            }
            cursor(c, down: dragging)
            DropView(size: 28, mood: dragging ? .wide : (t > 3.2 ? .happy : .awake), look: CGVector(dx: -0.5, dy: dragging ? -0.8 : -0.3))
                .scaleEffect(Guide.pop(Guide.ramp(t, 0.9, 1.2)))
                .offset(x: c.x + 13, y: c.y + 14)
        }
    }

    /// Days fill with ink; one of them opens.
    static let find = GuideScene(duration: 5.6) { t in
        let heat = [0, 1, 0, 2, 1, 0, 0, 3, 1, 0, 2, 4, 1, 0, 0, 2, 1, 0, 3, 0, 1]
        let pick = 11, cell: CGFloat = 26, gap: CGFloat = 5
        let origin = CGPoint(x: 42, y: 56)
        let target = CGPoint(x: origin.x + CGFloat(pick % 7) * (cell + gap) + 15, y: origin.y + CGFloat(pick / 7) * (cell + gap) + 15)
        let c = Guide.track(t, [(0, 330, 176), (1.5, 330, 176), (2.4, target.x, target.y), (3.0, target.x, target.y), (9, target.x + 30, target.y + 60)])
        return stage {
            ForEach(heat.indices, id: \.self) { i in
                RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                    .fill(heat[i] == 0 ? Ink.fill : Ink.wash(heat[i]))
                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).inset(by: -2).stroke(Ink.well, lineWidth: 1.6).opacity(i == pick ? Guide.ramp(t, 2.65, 2.75) : 0))
                    .frame(width: cell, height: cell)
                    .scaleEffect(Guide.pop(Guide.ramp(t, 0.2 + Double(i) * 0.04, 0.5 + Double(i) * 0.04)))
                    .offset(x: origin.x + CGFloat(i % 7) * (cell + gap), y: origin.y + CGFloat(i / 7) * (cell + gap))
            }
            ForEach(0..<3, id: \.self) { i in
                let p = Guide.pop(Guide.ramp(t, 2.8 + Double(i) * 0.12, 3.2 + Double(i) * 0.12))
                HStack(spacing: 9) {
                    RoundedRectangle(cornerRadius: 5).fill(Ink.fill).frame(width: 44, height: 30).sheet(radius: 5, edge: 2, lift: 0.5).rotationEffect(.degrees([-4, 3, -2][i]))
                    VStack(alignment: .leading, spacing: 6) {
                        Capsule().fill(Color(white: 0.86)).frame(width: [84, 70, 92][i], height: 6)
                        Capsule().fill(Ink.fill).frame(width: [60, 88, 50][i], height: 6)
                    }
                }
                .offset(x: 278, y: 44 + CGFloat(i) * 46 + (1 - p) * 10)
                .opacity(p)
            }
            cursor(c, down: t > 2.6 && t < 2.75)
            DropView(size: 30, mood: t > 3 ? .happy : .awake, look: CGVector(dx: 0.3, dy: -0.4)).offset(x: 130, y: 162)
        }
    }

    private struct CursorShape: Shape {
        func path(in rect: CGRect) -> Path {
            Path { p in
                p.move(to: CGPoint(x: 3, y: 3))
                p.addLine(to: CGPoint(x: 9, y: 21.6))
                p.addLine(to: CGPoint(x: 12.3, y: 13.3))
                p.addLine(to: CGPoint(x: 20.6, y: 10))
                p.closeSubpath()
            }
        }
    }
}

/// Plays a scene on a loop; one telling frame instead when "reduce motion" is on.
private struct GuideSceneView: View {
    let scene: GuideScene
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var started = Date()

    var body: some View {
        Group {
            if reduceMotion {
                scene.view(scene.duration * 0.7)
            } else {
                TimelineView(.animation) { context in
                    let t = context.date.timeIntervalSince(started).truncatingRemainder(dividingBy: scene.duration)
                    scene.view(t).opacity(min(Guide.ramp(t, 0, 0.3), 1 - Guide.ramp(t, scene.duration - 0.35, scene.duration)))
                }
            }
        }
        .frame(width: Guide.stage.width, height: Guide.stage.height)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
