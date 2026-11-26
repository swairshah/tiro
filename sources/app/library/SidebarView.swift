import SwiftUI
import TiroCore

struct SidebarView: View {
    @ObservedObject var model: LibraryModel
    let openSettings: () -> Void
    @State private var allPlaces = false

    static let width: CGFloat = 256

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            WindowDragArea().frame(height: 46)
            SearchField(model: model).padding(.horizontal, 14)
            MiniCalendar(model: model).padding(.horizontal, 18).padding(.top, 22)
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 22) {
                    if !model.places.isEmpty { placesSection }
                    if !model.tags.isEmpty { tagsSection }
                }
                .padding(.horizontal, 10)
                .padding(.top, 22)
                .padding(.bottom, 16)
            }
            .scrollIndicators(.never)
            .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.04), .init(color: .black, location: 0.94), .init(color: .clear, location: 1)],
                                 startPoint: .top, endPoint: .bottom))
            footer
        }
        .frame(width: Self.width)
        .frame(maxHeight: .infinity)
        .background(Ink.margin)
    }

    private var placesSection: some View {
        VStack(alignment: .leading, spacing: 1) {
            label("Places")
            ForEach(allPlaces ? model.places : Array(model.places.prefix(7))) { place in
                PlaceRow(place: place, selected: model.place?.key == place.key) {
                    model.place = model.place?.key == place.key ? nil : place
                }
            }
            if model.places.count > 7 {
                Button { withAnimation(.easeOut(duration: 0.2)) { allPlaces.toggle() } } label: {
                    Text(allPlaces ? "Fewer" : "\(model.places.count - 7) more")
                        .font(.system(size: 12))
                        .foregroundStyle(Ink.faint)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var tagsSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            label("Tags")
            FlowLayout(spacing: 5) {
                ForEach(model.tags.prefix(16), id: \.tag) { entry in
                    TagChip(tag: entry.tag, selected: model.tag == entry.tag, count: entry.count) {
                        model.tag = model.tag == entry.tag ? nil : entry.tag
                    }
                }
            }
            .padding(.horizontal, 8)
        }
    }

    private func label(_ text: String) -> some View {
        Text(text).font(.system(size: 12, weight: .medium)).foregroundStyle(Ink.faint).padding(.horizontal, 8).padding(.bottom, 4)
    }

    private var footer: some View {
        HStack(spacing: 10) {
            WatchingDrop(size: 26)
            Text(saying).font(.system(size: 12)).foregroundStyle(Ink.secondary).lineLimit(1)
            Spacer(minLength: 0)
            IconButton(symbol: "gearshape", help: "Settings", action: openSettings)
        }
        .padding(.leading, 18)
        .padding(.trailing, 10)
        .padding(.vertical, 12)
    }

    private var saying: String {
        let today = model.counts[When.dayName(Date())] ?? 0
        switch today {
        case 0: return model.total == 0 ? "hello!" : "nothing yet today"
        case 1: return "one note today"
        default: return "\(today) notes today"
        }
    }
}

private struct SearchField: View {
    @ObservedObject var model: LibraryModel
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .medium)).foregroundStyle(focused ? Ink.secondary : Ink.faint)
            TextField("Search", text: $model.searchText)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .focused($focused)
                .onSubmit { model.move(1) }
                .onKeyPress(.downArrow) { model.move(1); return .handled }
                .onKeyPress(.upArrow) { model.move(-1); return .handled }
                .onKeyPress(.escape) {
                    if model.searchText.isEmpty { focused = false } else { model.searchText = "" }
                    return .handled
                }
                .help("Words, \"phrases\", -not, site:arxiv.org, app:Xcode, #tag, on:yesterday, since:7d, has:quote")
            if !model.searchText.isEmpty {
                IconButton(symbol: "xmark", help: "Clear", size: 18, glyph: 9) { model.searchText = "" }
            } else if !focused {
                Text("⌘F").font(.system(size: 11, weight: .medium)).foregroundStyle(Ink.faint)
            }
        }
        .padding(.leading, 10)
        .padding(.trailing, 8)
        .frame(height: 32)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(focused ? Color.white : Ink.fill))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Ink.well.opacity(focused ? 0.28 : 0), lineWidth: 1))
        .contentShape(Rectangle())
        .onTapGesture { focused = true }
        .animation(.easeOut(duration: 0.14), value: focused)
        .onChange(of: model.focusSearch) { focused = true }
        .onChange(of: model.open?.id) { _, id in if id != nil, model.searchText.isEmpty { focused = false } }
    }
}

private struct PlaceRow: View {
    let place: Place
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                PlaceIcon(place: place, size: 18)
                Text(place.name).font(.system(size: 13, weight: selected ? .medium : .regular)).foregroundStyle(Ink.primary).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 6)
                Text("\(place.count)").font(.system(size: 11.5)).monospacedDigit().foregroundStyle(Ink.faint)
            }
            .padding(.horizontal, 8)
            .frame(height: 30)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(selected ? Color(white: 0.925) : (hovering ? Color(white: 0.955) : .clear)))
            .contentShape(Rectangle())
        }
        .buttonStyle(Press())
        .help(place.host ?? place.name)
        .onHover { hovering = $0 }
    }
}

/// A month, each day shaded by how much was noted.
struct MiniCalendar: View {
    @ObservedObject var model: LibraryModel
    @State private var hovered: Date?
    private let calendar = Calendar.current

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 0) {
                Button { model.mode = .month; model.clearSearch() } label: {
                    Text(model.month.formatted(.dateTime.month(.wide).year())).font(.system(size: 13, weight: .semibold)).foregroundStyle(Ink.primary)
                }
                .buttonStyle(.plain)
                .help("See the whole month")
                Spacer()
                IconButton(symbol: "chevron.left", help: "Previous month", size: 24, glyph: 10) { model.stepMonth(-1) }
                IconButton(symbol: "chevron.right", help: "Next month", size: 24, glyph: 10) { model.stepMonth(1) }
            }
            .padding(.trailing, -6)
            .padding(.leading, 4)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 7), spacing: 3) {
                ForEach(weekdays.indices, id: \.self) { i in
                    Text(weekdays[i]).font(.system(size: 10, weight: .medium)).foregroundStyle(Ink.faint).frame(height: 16)
                }
                ForEach(model.gridDays, id: \.self) { day in cell(day) }
            }
        }
    }

    private var weekdays: [String] {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        return (0..<7).map { symbols[($0 + calendar.firstWeekday - 1) % 7] }
    }

    private func cell(_ day: Date) -> some View {
        let count = model.counts[When.dayName(day)] ?? 0
        let level = Heat.level(count)
        let inMonth = calendar.isDate(day, equalTo: model.month, toGranularity: .month)
        let isToday = calendar.isDateInToday(day)
        let selected = model.mode == .day && !model.isSearching && day == model.day
        let shape = RoundedRectangle(cornerRadius: 7.5, style: .continuous)
        return Button { model.go(to: day) } label: {
            Text("\(calendar.component(.day, from: day))")
                .font(.system(size: 11.5, weight: isToday || count > 0 ? .semibold : .regular))
                .monospacedDigit()
                .foregroundStyle(level >= 3 ? Color.white : (isToday ? Ink.accent : (count > 0 ? Ink.primary : Ink.secondary)))
                .frame(maxWidth: .infinity)
                .frame(height: 26)
                .background(shape.fill(level > 0 ? Ink.wash(level) : (hovered == day ? Color(white: 0.94) : .clear)))
                .overlay(shape.inset(by: -1.5).stroke(Ink.well, lineWidth: 1.6).opacity(selected ? 1 : 0))
                .opacity(inMonth ? 1 : 0.32)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 ? day : (hovered == day ? nil : hovered) }
        .help(count == 0 ? DayName.full(day) : "\(DayName.full(day)): \(count) note\(count == 1 ? "" : "s")")
    }
}
