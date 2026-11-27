import Foundation

/// What's being gathered into a note while it's being taken: things picked up along the way and
/// the words typed, in the order it all happened, so that the last thing done can be taken back.
public struct Gathering<Item: Identifiable> {
    public enum TookBack { case item(Item), text }

    private enum Action {
        case added(Item.ID)
        /// A run of typing, and what was there before it.
        case typed(before: String)
    }

    public private(set) var items: [Item] = []
    public private(set) var text = ""
    private var history: [Action] = []
    /// Still in the same run of typing.
    private var typing = false
    /// The last thing taken back, until something else happens.
    private var undone: Undone?

    private enum Undone { case item(Item), text(String, before: String) }

    public init() {}

    public var isBlank: Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    public var isEmpty: Bool { items.isEmpty && isBlank }
    public var canPutBack: Bool { undone != nil }

    /// `at`: where among the items it goes, when it belongs earlier than the end (say, words that
    /// were being said while other things were picked up).
    public mutating func add(_ item: Item, at index: Int? = nil) {
        items.insert(item, at: min(max(index ?? items.count, 0), items.count))
        history.append(.added(item.id))
        typing = false
        undone = nil
    }

    public mutating func type(_ new: String) {
        guard new != text else { return }
        if !typing {
            history.append(.typed(before: text))
            typing = true
        }
        text = new
        undone = nil
    }

    /// Whatever is typed next is a new action.
    public mutating func pause() { typing = false }

    /// Something more became known about an item. Not an action: there's nothing to take back.
    public mutating func update(_ id: Item.ID, _ change: (inout Item) -> Void) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        change(&items[i])
    }

    /// Take an item out by name, whenever it was added.
    @discardableResult
    public mutating func remove(_ id: Item.ID) -> Item? {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return nil }
        return items.remove(at: i)
    }

    /// Take back the most recent action that still shows; nil when there's nothing left to.
    public mutating func takeBack() -> TookBack? {
        typing = false
        while let last = history.popLast() {
            switch last {
            case .added(let id):
                // Already taken out by name.
                guard let item = remove(id) else { continue }
                undone = .item(item)
                return .item(item)
            case .typed(let before):
                // Typed, then deleted again by hand.
                guard before != text else { continue }
                undone = .text(text, before: before)
                text = before
                return .text
            }
        }
        return nil
    }

    /// Undo the last `takeBack`, if nothing has happened since.
    public mutating func putBack() -> TookBack? {
        guard let undone else { return nil }
        self.undone = nil
        switch undone {
        case .item(let item):
            items.append(item)
            history.append(.added(item.id))
            return .item(item)
        case .text(let words, let before):
            text = words
            history.append(.typed(before: before))
            return .text
        }
    }
}
