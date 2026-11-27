import AppKit
import SwiftUI
import TiroCore

/// What the library window shows and why: a day, a month, everything, or whatever a search found.
@MainActor
final class LibraryModel: ObservableObject {
    enum Mode: String, CaseIterable { case all = "All", day = "Day", month = "Month" }

    let keeper: Keeper
    private let calendar = Calendar.current

    @Published var mode: Mode = .all { didSet { if mode != oldValue { reload() } } }
    @Published private(set) var day = Calendar.current.startOfDay(for: Date())
    /// First day of the month the calendars show.
    @Published private(set) var month = Calendar.current.startOfDay(for: Date())
    @Published var searchText = "" { didSet { if searchText != oldValue { reload() } } }
    @Published var place: Place? { didSet { if place != oldValue { reload() } } }
    @Published var tag: String? { didSet { if tag != oldValue { reload() } } }
    @Published private(set) var hits: [Hit] = []
    @Published private(set) var counts: [String: Int] = [:]
    @Published private(set) var places: [Place] = []
    @Published private(set) var tags: [(tag: String, count: Int)] = []
    @Published private(set) var total = 0
    /// What a search puts first.
    @Published var newestFirst = false { didSet { if newestFirst != oldValue { reload() } } }
    @Published private(set) var open: Note?
    /// A picture being looked at on its own.
    @Published var enlarged: URL?
    @Published private(set) var undo: (note: Note, trashed: URL)?
    /// Goes up when the search field should take the keyboard.
    @Published var focusSearch = 0
    private var undoTimer: Timer?

    init(keeper: Keeper) {
        self.keeper = keeper
        month = firstOfMonth(Date())
        reload()
    }

    // MARK: - What's shown

    /// Looking for something, rather than at a date.
    var isSearching: Bool { !searchText.trimmingCharacters(in: .whitespaces).isEmpty || place != nil || tag != nil }

    var words: [String] { Query(searchText).terms }

    /// In order of how well they match, so not by day.
    var isRanked: Bool { isSearching && !words.isEmpty && !newestFirst }

    func reload() {
        counts = keeper.days()
        places = keeper.places()
        tags = keeper.tags()
        total = keeper.count()
        // A place or tag whose last note is gone.
        if let place, !places.contains(where: { $0.key == place.key }) { self.place = nil }

        var query = Query()
        if isSearching {
            query = Query(searchText)
            if let place { query.places.append(place.key) }
            if let tag { query.tags.append(tag) }
            hits = keeper.search(query)
            if newestFirst { hits.sort { $0.note.createdAt > $1.note.createdAt } }
        } else {
            switch mode {
            case .day:
                query.from = day
                query.until = calendar.date(byAdding: .day, value: 1, to: day)
                // The latest first, as everywhere else.
                hits = keeper.search(query).sorted { $0.note.createdAt > $1.note.createdAt }
            case .month:
                let days = gridDays
                query.from = days.first
                query.until = days.last.flatMap { calendar.date(byAdding: .day, value: 1, to: $0) }
                hits = keeper.search(query, limit: 2000).sorted { $0.note.createdAt > $1.note.createdAt }
            case .all:
                hits = keeper.search(query)
            }
        }
        if let id = open?.id { open = keeper.note(id) }
    }

    /// Notes by day, in the order they're shown.
    var sections: [(day: Date, hits: [Hit])] {
        var out: [(day: Date, hits: [Hit])] = []
        for hit in hits {
            let day = calendar.startOfDay(for: hit.note.createdAt)
            if let i = out.firstIndex(where: { $0.day == day }) { out[i].hits.append(hit) } else { out.append((day, [hit])) }
        }
        return out
    }

    /// The weeks a month's calendar shows: whole ones, with the days either side.
    var gridDays: [Date] {
        guard let range = calendar.range(of: .day, in: .month, for: month) else { return [] }
        let lead = (calendar.component(.weekday, from: month) - calendar.firstWeekday + 7) % 7
        let weeks = Int(ceil(Double(lead + range.count) / 7))
        return (0..<(weeks * 7)).compactMap { calendar.date(byAdding: .day, value: $0 - lead, to: month) }
    }

    // MARK: - Going places

    func go(to date: Date) {
        let target = calendar.startOfDay(for: date)
        if mode == .day && !isSearching && target == day {
            mode = .all
            return
        }
        day = target
        month = firstOfMonth(day)
        clearSearch()
        mode = .day
        reload()
    }

    /// Back or forward by whatever is showing.
    func step(_ n: Int) {
        if mode == .month || isSearching {
            stepMonth(n)
        } else if let next = calendar.date(byAdding: .day, value: n, to: day) {
            go(to: next)
        }
    }

    func stepMonth(_ n: Int) {
        guard let next = calendar.date(byAdding: .month, value: n, to: month) else { return }
        month = next
        if mode == .month { reload() }
    }

    func today() {
        if mode == .month {
            month = firstOfMonth(Date())
            reload()
        } else {
            go(to: Date())
        }
    }

    func clearSearch() {
        searchText = ""
        place = nil
        tag = nil
    }

    private func firstOfMonth(_ date: Date) -> Date {
        calendar.date(from: calendar.dateComponents([.year, .month], from: date)) ?? date
    }

    // MARK: - One note

    func show(_ note: Note?) {
        withAnimation(.spring(response: 0.36, dampingFraction: 0.86)) { open = note }
    }

    /// From a link or the menu: its day, with it open.
    func reveal(_ id: String) {
        reload()
        guard let note = keeper.note(id) else { return }
        go(to: note.createdAt)
        show(note)
    }

    /// The next or previous note in what's shown.
    func move(_ n: Int) {
        // Search results and the stream read newest first; so does the list on screen.
        let list = hits.map(\.note)
        guard !list.isEmpty else { return }
        guard let current = list.firstIndex(where: { $0.id == open?.id }) else { return show(n > 0 ? list.first : list.last) }
        show(list[min(list.count - 1, max(0, current + n))])
    }

    func edit(_ id: String, _ change: (inout Note) -> Void) {
        guard var note = keeper.note(id) else { return }
        change(&note)
        note.updatedAt = Date()
        keeper.save(note)
    }

    func delete(_ note: Note) {
        if open?.id == note.id { show(nil) }
        guard let trashed = keeper.trash(note) else { return }
        withAnimation(.spring(response: 0.32, dampingFraction: 0.8)) { undo = (note, trashed) }
        undoTimer?.invalidate()
        undoTimer = Timer.scheduledTimer(withTimeInterval: 6, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { withAnimation(.easeOut(duration: 0.2)) { self?.undo = nil } }
        }
    }

    func undoDelete() {
        guard let undo else { return }
        keeper.restore(undo.note, from: undo.trashed)
        withAnimation(.easeOut(duration: 0.2)) { self.undo = nil }
        show(keeper.note(undo.note.id))
    }

    /// Esc: one thing at a time, the most recent first.
    func escape() -> Bool {
        if enlarged != nil { enlarged = nil }
        else if open != nil { show(nil) }
        else if isSearching { clearSearch() }
        else if mode != .all { mode = .all }
        else { return false }
        return true
    }
}

enum DayName {
    /// "Today", "Yesterday", or the weekday.
    static func title(_ date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return "Today" }
        if calendar.isDateInYesterday(date) { return "Yesterday" }
        return date.formatted(.dateTime.weekday(.wide))
    }

    static func full(_ date: Date) -> String {
        let sameYear = Calendar.current.isDate(date, equalTo: Date(), toGranularity: .year)
        return sameYear ? date.formatted(.dateTime.month(.wide).day()) : date.formatted(.dateTime.month(.wide).day().year())
    }

    static func time(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }
}
