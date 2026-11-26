import SwiftUI
import TiroCore

/// A month of days, each with its notes as a little pile of sheets that fans out under the pointer.
struct MonthView: View {
    @ObservedObject var model: LibraryModel
    private let calendar = Calendar.current

    var body: some View {
        let byDay = Dictionary(grouping: model.hits.map(\.note)) { calendar.startOfDay(for: $0.createdAt) }
        let days = model.gridDays
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                ForEach(weekdays, id: \.self) { name in
                    Text(name).font(.system(size: 11, weight: .medium)).foregroundStyle(Ink.faint).frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 10)
                }
            }
            GeometryReader { geo in
                let weeks = max(1, days.count / 7)
                let height = (geo.size.height - CGFloat(weeks - 1) * 6) / CGFloat(weeks)
                VStack(spacing: 6) {
                    ForEach(0..<weeks, id: \.self) { week in
                        HStack(spacing: 6) {
                            ForEach(days[(week * 7)..<(week * 7 + 7)], id: \.self) { day in
                                DayCell(day: day, notes: byDay[day] ?? [], inMonth: calendar.isDate(day, equalTo: model.month, toGranularity: .month), model: model)
                                    .frame(height: height)
                            }
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 22)
        .padding(.bottom, 22)
    }

    private var weekdays: [String] {
        let symbols = calendar.shortStandaloneWeekdaySymbols
        return (0..<7).map { symbols[($0 + calendar.firstWeekday - 1) % 7] }
    }
}

private struct DayCell: View {
    let day: Date
    let notes: [Note]
    let inMonth: Bool
    let model: LibraryModel
    @State private var hovering = false

    var body: some View {
        let isToday = Calendar.current.isDateInToday(day)
        Button { model.go(to: day) } label: {
            GeometryReader { geo in
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(hovering && !notes.isEmpty ? Ink.fill : (notes.isEmpty ? Color(white: 0.985) : Ink.hover))
                    if let pile = sheets(width: geo.size.width, height: geo.size.height) {
                        pile.frame(width: geo.size.width, height: geo.size.height, alignment: .bottom)
                    } else if !notes.isEmpty {
                        words.padding(.top, 32).padding(.horizontal, 10)
                    }
                    HStack {
                        Text("\(Calendar.current.component(.day, from: day))")
                            .font(.system(size: 12, weight: isToday || !notes.isEmpty ? .semibold : .regular))
                            .monospacedDigit()
                            .foregroundStyle(isToday ? Color.white : (notes.isEmpty ? Ink.faint : Ink.primary))
                            .frame(minWidth: 22, minHeight: 22)
                            .background(Circle().fill(isToday ? Ink.well : .clear))
                        Spacer(minLength: 0)
                        if notes.count > 1 {
                            Text("\(notes.count)").font(.system(size: 11, weight: .medium)).monospacedDigit().foregroundStyle(Ink.faint)
                        }
                    }
                    .padding(.leading, isToday ? 5 : 4)
                    .padding(.trailing, 10)
                    .padding(.top, 6)
                }
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .opacity(inMonth ? 1 : 0.4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.spring(response: 0.34, dampingFraction: 0.66), value: hovering)
        .help(notes.prefix(8).map { "\(DayName.time($0.createdAt))  \($0.headline)" }.joined(separator: "\n"))
        .accessibilityLabel("\(DayName.full(day)), \(notes.count) notes")
    }

    /// Up to three of the day's pictures, piled; nil when there are none (or no room).
    private func sheets(width: CGFloat, height: CGFloat) -> AnyView? {
        let urls = notes.reversed().compactMap { model.keeper.pictures(of: $0).first }.prefix(3)
        guard !urls.isEmpty, height > 64, width > 50 else { return nil }
        let w = min(width * 0.66, (height - 40) * 1.35), size = CGSize(width: w, height: w * 0.66)
        let pile = Array(urls.enumerated())
        return AnyView(
            ZStack {
                ForEach(pile.reversed(), id: \.element) { i, url in
                    let spread = CGFloat(i) - CGFloat(pile.count - 1) / 2
                    SheetThumb(url: url, size: size, tilt: hovering ? Double(spread) * 9 : [-3.0, 4.5, -7.0][i])
                        .offset(x: hovering ? spread * w * 0.36 : CGFloat(i) * 3, y: hovering ? abs(spread) * 5 - 4 : CGFloat(i) * -3)
                        .zIndex(Double(pile.count - i))
                }
            }
            .padding(.bottom, max(10, (height - 30 - size.height) / 2))
        )
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(notes.prefix(3)) { note in
                Text(note.headline).font(.system(size: 11)).foregroundStyle(Ink.secondary).lineLimit(2).multilineTextAlignment(.leading)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
