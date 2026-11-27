import SwiftUI
import TiroCore

enum ComposerLayout {
    static let width: CGFloat = 300
    static let radius: CGFloat = 17
    /// Room around the strip for its shadow, and for Tiro at its end.
    static let inset: CGFloat = 40
    static let drop: CGFloat = 28
    /// Where Tiro sits: the drop's top-left, from the strip's.
    static let perch = CGPoint(x: -9, y: -4)
    /// One line at rest, about five at most.
    static let minEditor: CGFloat = 25
    static let maxEditor: CGFloat = 104
}

/// Where a note is written: one quiet line beside the drop, so the page stays readable. It grows
/// as you type; what else was caught (page, selection, pictures) shows only when asked for.
struct ComposerView: View {
    @ObservedObject var draft: Draft
    @ObservedObject var stage: Stage
    let onKeep: () -> Void
    let onEscape: () -> Void
    let onDiscard: () -> Void
    let onHeight: (CGFloat) -> Void

    /// The strip's coming and going.
    @MainActor
    final class Stage: ObservableObject {
        @Published var open = false
        @Published var leaving = false
        @Published var showsDetails = false
        /// The drop has gone to the side; only the line is left to fold up.
        @Published var dropGone = false
        /// A word about what just happened.
        @Published var notice: String?
        /// Being talked to, through Hearsay.
        @Published var hearing: Hearing?

        func say(_ text: String) {
            withAnimation(.easeOut(duration: 0.15)) { notice = text }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                MainActor.assumeIsolated { if self?.notice == text { withAnimation(.easeOut(duration: 0.2)) { self?.notice = nil } } }
            }
        }
    }

    @State private var editorHeight = ComposerLayout.minEditor
    @State private var caret: CGFloat = 0
    @State private var listHeight: CGFloat = 60

    private let shape = RoundedRectangle(cornerRadius: ComposerLayout.radius, style: .continuous)

    var body: some View {
        ZStack(alignment: .topLeading) {
            strip
                .scaleEffect(stage.open ? 1 : 0.06, anchor: UnitPoint(x: 0.02, y: 0.3))
                .opacity(stage.open ? 1 : 0)
                .blur(radius: stage.open ? 0 : 3)
            DropView(size: ComposerLayout.drop, mood: mood, look: look)
                .scaleEffect(stage.leaving ? 1.12 : 1)
                .opacity(stage.dropGone ? 0 : 1)
                .offset(x: ComposerLayout.perch.x, y: ComposerLayout.perch.y)
                .allowsHitTesting(false)
        }
        .frame(width: ComposerLayout.width, alignment: .topLeading)
        .padding(ComposerLayout.inset)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var mood: DropView.Mood {
        if stage.leaving { return .happy }
        return draft.isReading || stage.hearing == .listening ? .wide : .awake
    }

    /// Along the line being written.
    private var look: CGVector {
        stage.leaving ? .zero : CGVector(dx: draft.isBlank ? 0.7 : 0.35 + caret * 0.65, dy: 0.35)
    }

    private var strip: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 8) {
                MarkdownEditor(
                    text: $draft.text, placeholder: placeholder, size: 13.5, focused: true, returnSubmits: true,
                    onHeight: { editorHeight = $0 }, onCaret: { caret = $0 }, onSubmit: onKeep, onCancel: onEscape,
                    onPasteImage: draft.paste, onUndo: { draft.canPutBack ? { draft.putBack(); return true }() : false }
                )
                .frame(height: min(ComposerLayout.maxEditor, max(ComposerLayout.minEditor, editorHeight)))
                caught
            }
            .padding(.leading, 25)
            .padding(.trailing, 8)
            .padding(.vertical, 4)
            if stage.showsDetails { details.transition(.opacity) }
        }
        .frame(width: ComposerLayout.width)
        .background {
            shape
                .fill(Theme.glassFill)
                .glassEffect(.regular.tint(Theme.glassTint), in: shape)
                .overlay(shape.strokeBorder(Theme.hairlineStrong, lineWidth: 0.5))
                .background(CardShadow(shape: shape, lift: 0.55))
                .background(WindowDragArea())
        }
        .background(GeometryReader { geo in
            Color.clear
                .onAppear { onHeight(geo.size.height) }
                .onChange(of: geo.size.height) { _, height in onHeight(height) }
        })
    }

    /// Says what it's about without a line of its own.
    private var placeholder: String {
        if draft.captures.count > 1 {
            let places = draft.placeCount
            return "\(draft.captures.count) things" + (places > 1 ? " from \(places) pages…" : "…")
        }
        return draft.captures.last?.quote == nil ? "note on \(draft.latest.place)…" : "why this bit?"
    }

    /// What came with the note, at a glance: a quote mark, a speck of the picture. Click for more.
    private var caught: some View {
        Button { withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { stage.showsDetails.toggle() } } label: {
            HStack(spacing: 5) {
                if let notice = stage.notice ?? stage.hearing.map({ $0 == .listening ? "listening…" : "writing it down…" }) {
                    Text(notice).font(Theme.font(11, weight: .medium)).foregroundStyle(Theme.muted).lineLimit(1).fixedSize().transition(.opacity)
                }
                if draft.captures.count > 1 {
                    Text("\(draft.captures.count)").font(Theme.font(11, weight: .semibold)).monospacedDigit().foregroundStyle(Theme.muted)
                        .contentTransition(.numericText()).transition(.scale.combined(with: .opacity))
                } else if draft.captures.last?.quote != nil {
                    Image(systemName: "quote.opening").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.muted.opacity(0.8)).transition(.scale.combined(with: .opacity))
                }
                if let picture = (draft.pictures.last { $0.isClip } ?? draft.pictures.last) {
                    Image(nsImage: picture.preview)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fill)
                        .frame(width: 24, height: 16, alignment: .top)
                        .sheet(radius: 3, edge: 1, lift: 0.25)
                        .rotationEffect(.degrees(-3))
                        .transition(.scale(scale: 0.3).combined(with: .opacity))
                } else {
                    Image(systemName: "ellipsis").font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.muted.opacity(0.7)).frame(width: 18)
                }
            }
            .frame(height: 26)
            .padding(.horizontal, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(Press())
        .help("What comes with this note")
        .accessibilityLabel("What comes with this note")
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 8) {
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 14) {
                    let captures = draft.captures
                    ForEach(Array(captures.enumerated()), id: \.element.id) { i, capture in
                        // Each page named once, however much was picked up or said there.
                        CaptureRow(capture: capture, draft: draft, showsPlace: i == 0 || !Timeline.samePlace(captures[i - 1].source, capture.source))
                            .transition(.opacity.combined(with: .move(edge: .bottom)))
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(GeometryReader { geo in
                    Color.clear.onAppear { listHeight = geo.size.height }.onChange(of: geo.size.height) { _, h in listHeight = h }
                })
            }
            .scrollIndicators(.never)
            .frame(height: min(230, listHeight))
            HStack(spacing: 6) {
                if !draft.earlier.isEmpty {
                    Text(draft.earlier.count == 1 ? "1 note here before" : "\(draft.earlier.count) notes here before")
                        .font(Theme.font(11)).foregroundStyle(Theme.muted.opacity(0.85)).lineLimit(1)
                        .help(draft.earlier.map(\.headline).joined(separator: "\n"))
                }
                Spacer(minLength: 0)
                GlassButton(symbol: "trash", help: "Let go of all of it", action: onDiscard)
            }
            .padding(.leading, 14)
            .padding(.trailing, 8)
        }
        .padding(.bottom, 7)
    }
}

/// One thing in the note: where from, what was selected, and its picture.
private struct CaptureRow: View {
    let capture: Draft.Capture
    @ObservedObject var draft: Draft
    var showsPlace = true

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if showsPlace {
                HStack(spacing: 5) {
                    PlaceIcon(source: capture.source, size: 14)
                    Text(capture.source.reading ?? capture.source.place).font(Theme.font(11.5, weight: .medium)).foregroundStyle(Theme.text).lineLimit(1)
                }
                .help([capture.source.url, capture.source.subject, capture.source.author].compactMap { $0 }.joined(separator: "\n"))
            }
            if showsPlace, let facts = capture.source.facts, !facts.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(facts.prefix(4)) { fact in
                        (Text(fact.label + "  ").foregroundStyle(Theme.muted.opacity(0.75)) + Text(fact.value).foregroundStyle(Theme.muted))
                            .font(Theme.font(11)).lineLimit(1).truncationMode(.middle)
                    }
                }
                .padding(.leading, 19)
            }
            if let quote = capture.quote { QuoteBlock(text: quote, lines: 3, onRemove: { draft.removeQuote(of: capture) }, font: Theme.font(12)) }
            if let said = capture.said { SaidLine(text: said, lines: 4, font: Theme.font(12)) }
            if !capture.pictures.isEmpty {
                HStack(spacing: 12) {
                    ForEach(Array(capture.pictures.enumerated()), id: \.element.id) { i, picture in
                        DraftSheet(picture: picture, tilt: i % 2 == 0 ? -2 : 2, onRemove: { draft.remove(picture, of: capture) })
                    }
                }
                .padding(.leading, 2)
                .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Where a note is about: the app's icon or the site's initial, and its name.
struct PlaceChip: View {
    let source: NoteSource

    var body: some View {
        HStack(spacing: 5) {
            PlaceIcon(source: source, size: 15)
            Text(source.place).font(Theme.font(11.5, weight: .medium)).foregroundStyle(Theme.muted).lineLimit(1).truncationMode(.middle)
        }
        .padding(.leading, 5)
        .padding(.trailing, 8)
        .padding(.vertical, 3)
        .background(Capsule().fill(Theme.slate.opacity(0.06)))
        .contentTransition(.opacity)
    }
}

/// What was selected, behind a bar of ink.
struct QuoteBlock: View {
    let text: String
    var lines: Int?
    var onRemove: (() -> Void)?
    var font = Theme.font(13)
    /// Words to mark, when a search found them.
    var found: [String] = []
    @State private var hovering = false

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Capsule().fill(Ink.well.opacity(0.28)).frame(width: 2.5)
            Text(marked)
                .font(font)
                .italic()
                .lineSpacing(2)
                .foregroundStyle(Theme.muted)
                .lineLimit(lines)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let onRemove {
                GlassButton(symbol: "xmark", help: "Leave the selection out", action: onRemove).opacity(hovering ? 1 : 0)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
    }

    private var marked: AttributedString {
        var out = AttributedString(text)
        NoteText.mark(&out, found)
        return out
    }
}

private struct DraftSheet: View {
    let picture: Draft.Picture
    let tilt: Double
    let onRemove: () -> Void
    @State private var hovering = false

    var body: some View {
        let aspect = picture.preview.size.width / max(1, picture.preview.size.height)
        let height = min(46, 110 / aspect)
        Image(nsImage: picture.preview)
            .resizable()
            .interpolation(.high)
            .frame(width: height * aspect, height: height)
            .sheet(radius: 6, edge: 2, lift: hovering ? 1.1 : 0.7)
            .overlay(alignment: .topTrailing) {
                Button(action: onRemove) {
                    Image(systemName: "xmark")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 17, height: 17)
                        .background(Circle().fill(Ink.well))
                        .overlay(Circle().strokeBorder(.white, lineWidth: 1.5))
                }
                .buttonStyle(Press())
                .help(picture.isClip ? "Leave this clip out" : "Leave the picture out")
                .offset(x: 7, y: -7)
                .opacity(hovering ? 1 : 0)
            }
            .rotationEffect(.degrees(hovering ? 0 : tilt))
            .onHover { hovering = $0 }
            .animation(.spring(response: 0.28, dampingFraction: 0.7), value: hovering)
    }
}

/// A small round button on glass.
struct GlassButton: View {
    let symbol: String
    let help: String
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(hover ? Theme.text : Theme.muted)
                .frame(width: 20, height: 20)
                .background(Circle().fill(Theme.slate.opacity(hover ? 0.09 : 0)))
                .contentShape(Circle())
        }
        .buttonStyle(Press())
        .onHover { hover = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}

/// Words said aloud, behind a small wave.
struct SaidLine: View {
    let text: String
    var lines: Int?
    var font = Theme.font(13)

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Image(systemName: "waveform").font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.muted).accessibilityLabel("Said")
            Text(text).font(font).foregroundStyle(Theme.text).lineLimit(lines).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
