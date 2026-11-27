import SwiftUI
import TiroCore

/// The middle of the window: a day as a timeline, or any other list of notes by day.
struct StreamView: View {
    @ObservedObject var model: LibraryModel
    /// Sharing the window with an open note.
    var compact = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Header(model: model, compact: compact)
            MainSearchBar(model: model)
                .padding(.leading, 32)
                .padding(.trailing, 24)
                .padding(.bottom, 14)
            if model.mode == .month && !model.isSearching {
                MonthView(model: model)
            } else if model.hits.isEmpty {
                nothing
            } else {
                list
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Ink.page)
    }

    private var list: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if model.mode == .day && !model.isSearching {
                        Timeline(hits: model.hits, model: model, compact: compact)
                    } else {
                        Timeline(hits: model.hits, model: model, compact: compact, dated: true)
                    }
                }
                .padding(.leading, 14)
                .padding(.trailing, 18)
                .padding(.bottom, 60)
            }
            .id("\(model.mode)-\(model.day)-\(model.isSearching)")
            .onChange(of: model.open?.id) { _, id in
                guard let id else { return }
                withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(id) }
            }
        }
    }

    @ViewBuilder private var nothing: some View {
        if model.isSearching {
            Nothing(title: "Nothing found", line: model.searchText.isEmpty ? "No notes here yet." : "Nothing noted about “\(model.searchText)”. Try fewer words.", mood: .wide)
        } else if model.total == 0 {
            Nothing(title: "Nothing noted yet", line: "", keys: Preferences.shared.chord.names)
        } else {
            Nothing(title: Calendar.current.isDateInToday(model.day) ? "Nothing yet today" : "A quiet day",
                    line: Calendar.current.isDateInToday(model.day) ? "" : "Nothing was noted on \(DayName.full(model.day)).",
                    keys: Calendar.current.isDateInToday(model.day) ? Preferences.shared.chord.names : [], mood: .asleep)
        }
    }
}

private struct SectionTitle: View {
    let day: Date
    @ObservedObject var model: LibraryModel

    var body: some View {
        Button { model.go(to: day) } label: {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(DayName.title(day)).font(.system(size: 15, weight: .semibold)).tracking(-0.15).foregroundStyle(Ink.primary)
                Text(DayName.full(day)).font(.system(size: 12.5)).foregroundStyle(Ink.faint)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.leading, 18)
        .padding(.top, 12)
        .padding(.bottom, 6)
    }
}

/// Notes down a thread of ink, each at its time, with the long gaps said aloud.
private struct Timeline: View {
    let hits: [Hit]
    @ObservedObject var model: LibraryModel
    var compact = false
    /// Not one day's notes: each says its date, and there's no thread through them.
    var dated = false

    private var gutter: CGFloat { compact ? 64 : 76 }

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 2) {
            ForEach(Array(hits.enumerated()), id: \.element.note.id) { i, hit in
                if let gap = gap(before: i) {
                    Text(gap).font(.system(size: 11)).foregroundStyle(Ink.faint).padding(.leading, gutter + 30).padding(.vertical, 6)
                }
                HStack(alignment: .top, spacing: 0) {
                    VStack(alignment: .trailing, spacing: 2) {
                        if dated { Text(date(hit.note.createdAt)).foregroundStyle(Ink.secondary) }
                        Text(DayName.time(hit.note.createdAt)).foregroundStyle(Ink.faint)
                    }
                    .font(.system(size: 11.5))
                    .monospacedDigit()
                    .lineLimit(1)
                    .frame(width: gutter, alignment: .trailing)
                    .padding(.top, 15)
                    Circle()
                        .fill(model.open?.id == hit.note.id ? Ink.accent : Ink.well.opacity(0.85))
                        .frame(width: 7, height: 7)
                        .frame(width: 26)
                        .padding(.top, 19)
                    NoteRow(hit: hit, model: model, compact: compact)
                }
                .id(hit.note.id)
            }
        }
        .background(alignment: .topLeading) {
            // The thread fades out at both ends rather than stopping.
            Rectangle()
                .fill(Ink.well.opacity(0.10))
                .frame(width: 1.5)
                .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.06), .init(color: .black, location: 0.9), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
                .padding(.leading, gutter + 13 - 0.75)
                .opacity(hits.count > 1 && !dated ? 1 : 0)
        }
    }

    private func date(_ date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) || calendar.isDateInYesterday(date) { return DayName.title(date) }
        return calendar.isDate(date, equalTo: Date(), toGranularity: .year) ? date.formatted(.dateTime.month(.abbreviated).day()) : date.formatted(.dateTime.month(.abbreviated).day().year(.twoDigits))
    }

    private func gap(before i: Int) -> String? {
        guard i > 0, !model.isSearching else { return nil }
        let seconds = abs(hits[i].note.createdAt.timeIntervalSince(hits[i - 1].note.createdAt))
        guard seconds >= 2 * 3600 else { return nil }
        let hours = Int((seconds / 3600).rounded())
        return model.mode == .day ? "\(hours) hours later" : "\(hours) hours earlier"
    }
}

private struct Header: View {
    @ObservedObject var model: LibraryModel
    let compact: Bool

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 24, weight: .semibold)).tracking(-0.5).foregroundStyle(Ink.primary).lineLimit(1).contentTransition(.opacity)
                Text(subtitle).font(.system(size: 13)).foregroundStyle(Ink.secondary).lineLimit(1).contentTransition(.numericText())
            }
            Spacer(minLength: 12)
            if model.isSearching {
                if !model.words.isEmpty, !compact {
                    QuietButton(title: model.newestFirst ? "Newest first" : "Best match first", symbol: "arrow.up.arrow.down") { model.newestFirst.toggle() }
                }
                QuietButton(title: "Clear", symbol: "xmark") { model.clearSearch() }
            } else {
                if model.mode != .all {
                    HStack(spacing: 0) {
                        IconButton(symbol: "chevron.left", help: model.mode == .day ? "The day before" : "The month before") { model.step(-1) }
                        if !compact { QuietButton(title: "Today") { model.today() } }
                        IconButton(symbol: "chevron.right", help: model.mode == .day ? "The day after" : "The month after") { model.step(1) }
                    }
                }
                ModeSwitch(mode: $model.mode)
            }
        }
        .padding(.leading, 32)
        .padding(.trailing, 24)
        .padding(.top, 30)
        .padding(.bottom, 16)
        .background(WindowDragArea())
        .animation(.easeOut(duration: 0.15), value: title)
    }

    private var title: String {
        if model.isSearching {
            if let place = model.place, model.searchText.isEmpty { return place.name }
            if let tag = model.tag, model.searchText.isEmpty { return "#\(tag)" }
            return "“\(model.searchText)”"
        }
        switch model.mode {
        case .day: return DayName.title(model.day)
        case .month: return model.month.formatted(.dateTime.month(.wide).year())
        case .all: return "Everything"
        }
    }

    private var subtitle: String {
        let n = model.mode == .month && !model.isSearching
            ? model.hits.filter { Calendar.current.isDate($0.note.createdAt, equalTo: model.month, toGranularity: .month) }.count
            : (model.mode == .all && !model.isSearching ? model.total : model.hits.count)
        let notes = n == 1 ? "1 note" : "\(n) notes"
        if model.isSearching {
            var parts = [notes]
            if let place = model.place, !model.searchText.isEmpty { parts.append("in \(place.name)") }
            if let tag = model.tag, !model.searchText.isEmpty || model.place != nil { parts.append("tagged #\(tag)") }
            return parts.joined(separator: " ")
        }
        switch model.mode {
        case .day:
            let places = compact ? 1 : Set(model.hits.map(\.note.source.placeKey)).count
            return "\(DayName.full(model.day)) · " + (n == 0 ? "no notes" : notes + (places > 1 ? " from \(places) places" : ""))
        case .month, .all:
            return n == 0 ? "No notes" : notes
        }
    }
}

private struct ModeSwitch: View {
    @Binding var mode: LibraryModel.Mode
    @Namespace private var space

    var body: some View {
        HStack(spacing: 0) {
            ForEach(LibraryModel.Mode.allCases, id: \.self) { option in
                Button { withAnimation(.spring(response: 0.3, dampingFraction: 0.82)) { mode = option } } label: {
                    Text(option.rawValue)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(mode == option ? Ink.primary : Ink.secondary)
                        .padding(.horizontal, 12)
                        .frame(height: 24)
                        .background {
                            if mode == option {
                                Capsule().fill(Ink.card).shadow(color: .black.opacity(0.12), radius: 2.5, y: 1).matchedGeometryEffect(id: "on", in: space)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(Capsule().fill(Ink.fill))
        .fixedSize()
    }
}

private struct MainSearchBar: View {
    @ObservedObject var model: LibraryModel
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(focused ? Ink.secondary : Ink.faint)
            TextField("Search notes, quotes, sites, #tags…", text: $model.searchText)
                .textFieldStyle(.plain)
                .font(.system(size: 13.5))
                .foregroundStyle(Ink.primary)
                .focused($focused)
                .onSubmit { model.move(1) }
                .onKeyPress(.downArrow) { model.move(1); return .handled }
                .onKeyPress(.upArrow) { model.move(-1); return .handled }
                .onKeyPress(.escape) {
                    if !model.searchText.isEmpty {
                        model.searchText = ""
                    } else {
                        focused = false
                        _ = model.escape()
                    }
                    return .handled
                }
                .help("Words, \"phrases\", -not, site:arxiv.org, app:Xcode, #tag, on:yesterday, since:7d, has:quote")
            if !model.searchText.isEmpty {
                IconButton(symbol: "xmark", help: "Clear", size: 20, glyph: 9.5) { model.searchText = "" }
            } else if !focused {
                Text("⌘F").font(.system(size: 11, weight: .medium)).foregroundStyle(Ink.faint)
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, 10)
        .frame(height: 36)
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(focused ? Ink.card : Ink.fill))
        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Ink.well.opacity(focused ? 0.32 : 0), lineWidth: 1))
        .contentShape(Rectangle())
        .onTapGesture { focused = true }
        .animation(.easeOut(duration: 0.14), value: focused)
        .onChange(of: model.focusSearch) { focused = true }
        .onChange(of: model.open?.id) { _, id in if id != nil, model.searchText.isEmpty { focused = false } }
    }
}
