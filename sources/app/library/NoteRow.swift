import SwiftUI
import TiroCore

/// A note in a list: what was written, what it's about, and the page it was on.
struct NoteRow: View {
    let hit: Hit
    @ObservedObject var model: LibraryModel
    var compact = false
    @State private var hovering = false

    private var note: Note { hit.note }
    private var selected: Bool { model.open?.id == note.id }
    @ObservedObject private var preferences = Preferences.shared
    private var scale: CGFloat { preferences.textSize.scale }

    var body: some View {
        HStack(alignment: .top, spacing: compact ? 12 : 18) {
            VStack(alignment: .leading, spacing: 7) {
                if !note.isBlank { NoteText(text: note.text, found: model.words, size: 15 * scale, lines: 7) }
                else if !note.said.isEmpty { NoteText(text: note.said.joined(separator: "\n\n"), found: model.words, size: 15 * scale, lines: 7) }
                if let quote = note.quotes.first {
                    QuoteBlock(text: quote, lines: note.isBlank && note.said.isEmpty ? 5 : 2, font: .system(size: 13.5 * scale), found: model.words)
                }
                SnippetText(hit: hit)
                if !extraTags.isEmpty {
                    FlowLayout(spacing: 5) { ForEach(extraTags, id: \.self) { TagChip(tag: $0) } }
                }
                HStack(spacing: 6) {
                    PlaceIcon(source: note.source, size: 13)
                    Text(note.source.place).font(.system(size: 11.5, weight: .medium)).foregroundStyle(Ink.faint).lineLimit(1).layoutPriority(1)
                    if let reading = reading {
                        Text(reading).font(.system(size: 11.5)).foregroundStyle(Ink.faint.opacity(0.8)).lineLimit(1).truncationMode(.tail)
                    }
                    if !note.pieces.isEmpty {
                        Text("· \(gathered)").font(.system(size: 11.5)).foregroundStyle(Ink.faint).lineLimit(1)
                    }
                }
                .padding(.top, 1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            let pictures = model.keeper.pictures(of: note)
            // A picture picked out leads; the page's own picture only when there's nothing else.
            if let first = pictures.first(where: { !Timeline.isPageShot($0.lastPathComponent) }) ?? pictures.first {
                SheetThumb(url: first, size: compact ? CGSize(width: 78, height: 54) : CGSize(width: 132, height: 86), tilt: hovering || selected ? 0 : tilt)
                    .animation(.spring(response: 0.3, dampingFraction: 0.65), value: hovering)
                    .padding(.top, 2)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(selected ? Ink.fill : (hovering ? Ink.hover : .clear)))
        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .onTapGesture { model.show(selected ? nil : note) }
        .onHover { hovering = $0 }
        .contextMenu { NoteMenu(note: note, model: model) }
        .animation(.easeOut(duration: 0.12), value: hovering)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { model.show(note) }
    }

    private var reading: String? {
        // Where in it, when the app said: the branch, how far into the video, which page.
        let where_ = ["branch", "position", "page"].lazy.compactMap { note.source.fact($0) }.first
        return [note.source.reading, where_].compactMap { $0 }.joined(separator: " · ").nilIfEmpty
    }

    /// Each sheet lies its own way, always the same.
    private var tilt: Double {
        let sum = note.id.unicodeScalars.reduce(0) { $0 + Int($1.value) }
        return [-2.6, 1.8, -1.4, 2.4, -2.0, 1.2][sum % 6]
    }

    /// Tags not already visible in the text.
    private var extraTags: [String] {
        let written = Set(Tags.inText(note.text))
        return note.tags.filter { !written.contains($0) }
    }

    /// "and 3 more, from arXiv and GitHub"
    private var gathered: String {
        var places: [String] = []
        for source in note.pieces.map(\.source) where !places.contains(source.place) { places.append(source.place) }
        let more = "and \(note.pieces.count) more"
        return places == [note.source.place] ? more : more + ", from " + ListFormatter.localizedString(byJoining: places)
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

struct NoteMenu: View {
    let note: Note
    let model: LibraryModel

    var body: some View {
        if note.source.url != nil || note.source.bundle != nil {
            Button(note.source.kind == .web ? "Open Page" : "Open \(note.source.place)") { model.keeper.revisit(note) }
        }
        Button("Copy as Markdown") { model.keeper.copyMarkdown(note) }
        if let url = note.source.url {
            Button("Copy Link") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(Page.link(url, to: note.quote), forType: .string)
            }
        }
        Button("Show in Finder") { model.keeper.reveal(note) }
        Divider()
        Button("Delete", role: .destructive) { model.delete(note) }
    }
}
