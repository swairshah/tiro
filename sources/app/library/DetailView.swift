import SwiftUI
import VisionKit
import TiroCore

/// An open note: the page as it looked, what was written (still editable), what was selected,
/// and everything known about where it was.
struct DetailView: View {
    let note: Note
    @ObservedObject var model: LibraryModel
    @State private var text = ""
    @State private var saving: DispatchWorkItem?
    @State private var editorHeight: CGFloat = 60
    @State private var showsPage = true
    @State private var showsDetails = false
    @State private var copied = false
    @ObservedObject private var preferences = Preferences.shared
    private var scale: CGFloat { preferences.textSize.scale }
    /// Read just now, for a note kept before pages were.
    @State private var article: String?

    private let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)

    var body: some View {
        VStack(spacing: 0) {
            bar
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 18) {
                    place
                    editor
                    timeline
                    tagsRow
                    pageText
                    related
                    facts
                }
                .padding(.horizontal, 24)
                .padding(.top, 4)
                .padding(.bottom, 28)
            }
            .scrollIndicators(.automatic)
        }
        .background(PaperCard(shape: shape, lift: 1))
        .clipShape(shape.inset(by: -40))
        .onAppear { text = note.text }
        .task(id: note.id) { article = await model.keeper.readArticle(of: note) }
        .onDisappear(perform: saveNow)
        // Changed from outside (the command line, another editor) and not here.
        .onChange(of: note.text) { _, new in if saving == nil { text = new } }
    }

    // MARK: - Parts

    private var bar: some View {
        HStack(spacing: 2) {
            Text("\(DayName.title(note.createdAt)), \(DayName.time(note.createdAt))").font(.system(size: 12, weight: .medium)).foregroundStyle(Ink.secondary)
            Spacer()
            if note.source.url != nil || note.source.bundle != nil {
                QuietButton(title: openTitle, symbol: "arrow.up.right") { model.keeper.revisit(note) }
                    .help(note.quote != nil && note.source.kind == .web ? "Opens the page at what you selected" : "Back to where this was noted")
                    .padding(.trailing, 4)
            }
            IconButton(symbol: copied ? "checkmark" : "doc.on.doc", help: "Copy as Markdown") {
                model.keeper.copyMarkdown(note)
                copied = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { copied = false }
            }
            .contentTransition(.symbolEffect(.replace))
            IconButton(symbol: "folder", help: "Show in Finder") { model.keeper.reveal(note) }
            IconButton(symbol: "trash", help: "Delete") { model.delete(note) }
            IconButton(symbol: "xmark", help: "Close", glyph: 11) { model.show(nil) }
        }
        .padding(.leading, 24)
        .padding(.trailing, 12)
        .frame(height: 52)
    }

    /// The note in the order it happened: for each page what was highlighted, pictured and said
    /// there (and a small picture of the page, when there's no article of it below). The first
    /// page is named above.
    private var timeline: some View {
        let sections = Timeline.of(note), folder = model.keeper.library.folder(for: note)
        return VStack(alignment: .leading, spacing: 22) {
            ForEach(Array(sections.enumerated()), id: \.offset) { i, section in
                VStack(alignment: .leading, spacing: 12) {
                    if i > 0 { sectionHeader(section) }
                    // The page itself, where it was read: its article, or else its picture.
                    let page = section.source.url.flatMap { articles[Page.key($0)] }
                    if let page { PageReader(html: page, scale: scale) }
                    if !section.pageShots.isEmpty, page == nil {
                        FlowLayout(spacing: 12) {
                            ForEach(section.pageShots, id: \.self) { name in
                                let url = folder.appendingPathComponent(name)
                                Enlargeable(url: url, model: model) { SheetThumb(url: url, size: CGSize(width: 96, height: 62)) }
                                    .help("The page as it looked")
                            }
                        }
                    }
                    ForEach(Array(section.entries.enumerated()), id: \.offset) { _, entry in
                        switch entry {
                        case .quote(let quote):
                            QuoteBlock(text: quote, font: .system(size: 13.5 * scale)).textSelection(.enabled)
                        case .image(let name):
                            let url = folder.appendingPathComponent(name)
                            Enlargeable(url: url, model: model) {
                                Picture(url: url, pixels: 1000) { image in
                                    Image(nsImage: image)
                                        .resizable()
                                        .interpolation(.high)
                                        .aspectRatio(contentMode: .fit)
                                        // As wide as its shape allows at that height, and no wider.
                                        .frame(maxWidth: 240 * image.size.width / max(1, image.size.height), maxHeight: 240)
                                        .sheet(radius: 8, edge: 2.5)
                                }
                            }
                            .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
                        case .said(let words):
                            SaidLine(text: words, font: .system(size: 14.5 * scale)).textSelection(.enabled)
                        }
                    }
                }
            }
        }
    }

    /// Each page's article, by its address.
    private var articles: [String: String] { Articles.byPage(model.keeper.library.pageHTML(of: note) ?? article ?? "") }

    /// Where the note went next: click to go back there.
    private func sectionHeader(_ section: Timeline.Section) -> some View {
        let quote = section.entries.lazy.compactMap { if case .quote(let q) = $0 { q } else { nil } }.first
        return Button { model.keeper.revisit(section.source, quote: quote) } label: {
            HStack(spacing: 6) {
                PlaceIcon(source: section.source, size: 15)
                Text(section.source.reading ?? section.source.place).font(.system(size: 12.5, weight: .medium)).foregroundStyle(Ink.secondary).lineLimit(1)
                Text(DayName.time(section.at)).font(.system(size: 11.5)).monospacedDigit().foregroundStyle(Ink.faint).fixedSize()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help((["Back to where this was added"] + (section.source.facts ?? []).map { "\($0.label): \($0.value)" }).joined(separator: "\n"))
    }

    private var place: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 7) {
                PlaceIcon(source: note.source, size: 18)
                Button {
                    model.clearSearch()
                    model.place = model.places.first { $0.key == note.source.placeKey }
                } label: {
                    Text(note.source.place).font(.system(size: 12.5, weight: .medium)).foregroundStyle(Ink.secondary)
                }
                .buttonStyle(.plain)
                .help("All notes from \(note.source.place)")
                if let subject = note.source.subject, subject != note.source.reading {
                    Text(subject).font(.system(size: 12.5)).foregroundStyle(Ink.faint).lineLimit(1).truncationMode(.middle)
                }
            }
            if let reading = note.source.reading {
                Text(reading)
                    .font(.system(size: 17 * scale, weight: .semibold))
                    .tracking(-0.2)
                    .lineSpacing(1.5)
                    .foregroundStyle(Ink.primary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let byline { Text(byline).font(.system(size: 12.5)).foregroundStyle(Ink.secondary) }
        }
    }

    private var openTitle: String {
        if note.source.kind == .web { return "Open page" }
        if note.source.fact("directory") != nil { return "Open folder" }
        return note.source.reopen != nil || note.source.url != nil ? "Open it" : "Open \(note.source.place)"
    }

    private var byline: String? {
        let published = note.source.published.map { raw in
            ((try? Date(raw, strategy: .iso8601)) ?? When.span(String(raw.prefix(10)))?.start).map { DayName.full($0) } ?? raw
        }
        let parts = [note.source.author, published].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private var editor: some View {
        MarkdownEditor(text: $text, placeholder: "add a thought…", size: 15 * scale, onHeight: { editorHeight = $0 }, onCancel: { model.show(nil) })
            .frame(height: max(52, editorHeight + 6))
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Ink.hover))
            .onChange(of: text) { _, new in
                guard new != note.text else { return }
                saving?.cancel()
                let id = note.id, model = model
                let work = DispatchWorkItem {
                    MainActor.assumeIsolated {
                        model.edit(id) { $0.text = new }
                        saving = nil
                    }
                }
                saving = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
            }
    }

    private func saveNow() {
        guard let saving else { return }
        saving.cancel()
        let new = text
        model.edit(note.id) { $0.text = new }
        self.saving = nil
    }

    @ViewBuilder private var tagsRow: some View {
        if !note.tags.isEmpty {
            FlowLayout(spacing: 5) {
                ForEach(note.tags, id: \.self) { tag in
                    TagChip(tag: tag) {
                        model.clearSearch()
                        model.tag = tag
                    }
                }
            }
        }
    }

    private var facts: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { showsDetails.toggle() } } label: {
                HStack(spacing: 6) {
                    Text("Details").font(.system(size: 12, weight: .medium))
                    Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold)).rotationEffect(.degrees(showsDetails ? 90 : 0))
                }
                .foregroundStyle(Ink.faint)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if showsDetails {
                VStack(alignment: .leading, spacing: 6) {
                    fact("Noted", "\(note.createdAt.formatted(.dateTime.weekday(.wide).month(.wide).day().year())) at \(DayName.time(note.createdAt))")
                    if note.updatedAt.timeIntervalSince(note.createdAt) > 120 { fact("Edited", note.updatedAt.formatted(.relative(presentation: .named))) }
                    if let url = note.source.url, note.source.kind == .web {
                        fact("Page", url.replacingOccurrences(of: #"^https?://(www\.)?"#, with: "", options: .regularExpression))
                    }
                    ForEach(note.source.facts ?? []) { fact($0.label, $0.value) }
                    if let app = note.source.app, note.source.kind != .app || note.source.window != nil { fact("App", app) }
                    if let window = note.source.window, window != note.source.title, note.source.kind != .web { fact("Window", window) }
                    if let summary = note.source.summary { fact("About", summary) }
                }
                .padding(.top, 2)
                .transition(.opacity)
            }
        }
    }

    private func factLabel(_ label: String) -> some View {
        Text(label).font(.system(size: 11.5)).foregroundStyle(Ink.faint).frame(width: 66, alignment: .leading)
    }

    private func fact(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            factLabel(label)
            Text(value).font(.system(size: 11.5)).foregroundStyle(Ink.secondary).lineLimit(4).truncationMode(.middle).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder private var pageText: some View {
        // Each page's article is in its place above; this is for notes without any.
        if articles.isEmpty, let words = model.keeper.library.pageText(of: note) ?? model.keeper.library.screenText(of: note) {
            VStack(alignment: .leading, spacing: 10) {
                pageToggle("What the page said")
                if showsPage {
                    Text(String(words.prefix(8000)))
                        .font(.system(size: 12.5))
                        .lineSpacing(3)
                        .foregroundStyle(Ink.secondary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .transition(.opacity)
                }
            }
        }
    }


    private func pageToggle(_ title: String) -> some View {
        Button { withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { showsPage.toggle() } } label: {
            HStack(spacing: 6) {
                Text(title).font(.system(size: 12.5, weight: .medium))
                Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold)).rotationEffect(.degrees(showsPage ? 90 : 0))
            }
            .foregroundStyle(Ink.secondary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private var related: some View {
        let others = note.source.url.map { model.keeper.notes(onPage: $0).filter { $0.id != note.id } } ?? []
        if !others.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                Text("Also on this page").font(.system(size: 12, weight: .medium)).foregroundStyle(Ink.faint).padding(.bottom, 4)
                ForEach(others.prefix(6)) { other in
                    Button { model.show(other) } label: {
                        HStack(spacing: 8) {
                            Circle().fill(Ink.well.opacity(0.7)).frame(width: 5, height: 5)
                            Text(other.headline).font(.system(size: 13)).foregroundStyle(Ink.primary).lineLimit(1)
                            Spacer(minLength: 8)
                            Text(DayName.full(other.createdAt)).font(.system(size: 11.5)).foregroundStyle(Ink.faint)
                        }
                        .padding(.vertical, 5)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

/// Click to see it large.
private struct Enlargeable<Content: View>: View {
    let url: URL
    let model: LibraryModel
    @ViewBuilder let content: Content
    @State private var hovering = false

    var body: some View {
        Button { withAnimation(.spring(response: 0.34, dampingFraction: 0.84)) { model.enlarged = url } } label: { content }
            .buttonStyle(Press())
            .scaleEffect(hovering ? 1.012 : 1)
            .onHover { hovering = $0 }
            .animation(.easeOut(duration: 0.18), value: hovering)
            .help("See it large")
    }
}

/// One picture over everything; click anywhere or press Esc to go back.
struct Lightbox: View {
    let url: URL
    let close: () -> Void

    var body: some View {
        ZStack {
            Rectangle().fill(Ink.page.opacity(0.84)).background(.ultraThinMaterial).onTapGesture(perform: close)
            // Its words can be selected and copied, as in Preview (Live Text).
            Picture(url: url, pixels: 2400) { image in
                LiveTextImage(image: image).aspectRatio(image.size, contentMode: .fit).sheet(radius: 12, edge: 4, lift: 1.6)
            }
            .padding(44)
        }
        .overlay(alignment: .topTrailing) {
            HStack(spacing: 4) {
                QuietButton(title: "Open in Preview") { NSWorkspace.shared.open(url) }
                IconButton(symbol: "xmark", help: "Close", action: close)
            }
            .padding(14)
        }
    }
}

/// A picture whose words can be selected, copied and looked up, like any picture opened in Preview.
struct LiveTextImage: NSViewRepresentable {
    let image: NSImage

    func makeNSView(context: Context) -> NSImageView {
        let view = NSImageView(image: image)
        view.imageScaling = .scaleProportionallyUpOrDown
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        let overlay = ImageAnalysisOverlayView()
        overlay.frame = view.bounds
        overlay.autoresizingMask = [.width, .height]
        overlay.trackingImageView = view
        overlay.preferredInteractionTypes = .automatic
        view.addSubview(overlay)
        Task { @MainActor in
            let analysis = try? await ImageAnalyzer().analyze(image, orientation: .up, configuration: ImageAnalyzer.Configuration([.text]))
            overlay.analysis = analysis
        }
        return view
    }

    func updateNSView(_ view: NSImageView, context: Context) {}
}
