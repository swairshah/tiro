import Foundation

/// The modifier keys, left and right told apart by their device bits (IOLLEvent.h).
public struct ModifierKeys: OptionSet, Hashable, Codable, Sendable {
    public let rawValue: UInt64
    public init(rawValue: UInt64) { self.rawValue = rawValue }

    public static let leftControl = ModifierKeys(rawValue: 0x0001)
    public static let leftShift = ModifierKeys(rawValue: 0x0002)
    public static let rightShift = ModifierKeys(rawValue: 0x0004)
    public static let leftCommand = ModifierKeys(rawValue: 0x0008)
    public static let rightCommand = ModifierKeys(rawValue: 0x0010)
    public static let leftOption = ModifierKeys(rawValue: 0x0020)
    public static let rightOption = ModifierKeys(rawValue: 0x0040)
    public static let rightControl = ModifierKeys(rawValue: 0x2000)
    public static let function = ModifierKeys(rawValue: 0x80_0000)

    public static let all: ModifierKeys = [
        .leftControl, .leftShift, .rightShift, .leftCommand, .rightCommand, .leftOption, .rightOption, .rightControl, .function,
    ]

    /// The modifiers in an event's raw flags.
    public init(flags: UInt64) { self.init(rawValue: flags & ModifierKeys.all.rawValue) }

    public var count: Int { rawValue.nonzeroBitCount }

    /// What each key is called on a key chip, in the order people say them.
    public var names: [String] {
        let table: [(ModifierKeys, String)] = [
            (.function, "fn"), (.leftControl, "left ⌃"), (.rightControl, "right ⌃"), (.leftShift, "left ⇧"), (.rightShift, "right ⇧"),
            (.leftOption, "left ⌥"), (.rightOption, "right ⌥"), (.leftCommand, "left ⌘"), (.rightCommand, "right ⌘"),
        ]
        return table.filter { contains($0.0) }.map(\.1)
    }
}

/// Turns raw key events into Tiro's one gesture: hold exactly these modifiers together, then let
/// go (a note) or drag first (a clip). Twice in quick succession is its own thing (save). Typing a letter or adding another modifier while they're
/// down means it was a shortcut or a special character, and nothing happens.
public struct ChordDetector: Sendable {
    public enum Event: Equatable, Sendable {
        /// The keys are all down: Tiro shows itself.
        case armed
        /// Let go without doing anything else: take a note.
        case fired
        /// And again, right after: save.
        case doubled
        /// It was something else after all.
        case cancelled
    }

    public var chord: ModifierKeys
    /// Held this long without letting go, it was probably a pause rather than a tap. Tiro stays up
    /// (you may be aiming) but the note still opens on release, so there is no time limit here.
    private enum State { case idle, armed, spent }
    private var state = State.idle
    /// This long after letting go, pressing again makes it a double press.
    public static let doubleWindow: TimeInterval = 0.4
    private var firedAt: TimeInterval = -.infinity
    /// The press under way is the second of two.
    public private(set) var isSecond = false

    public init(chord: ModifierKeys) { self.chord = chord }

    public var isArmed: Bool { state == .armed }

    /// `t`: seconds on any steady clock.
    public mutating func modifiers(_ held: ModifierKeys, at t: TimeInterval) -> Event? {
        let soon = t - firedAt <= Self.doubleWindow
        switch state {
        case .idle:
            guard held == chord, !chord.isEmpty else {
                // Extra keys already down: whatever this is, it isn't the chord. Wait for a clean start.
                if held.contains(chord), !chord.isEmpty { state = .spent }
                return nil
            }
            return arm(second: soon)
        case .armed:
            if held == chord { return nil }
            if chord.isSuperset(of: held) {
                state = held.isEmpty ? .idle : .spent
                // A third press starts over rather than doubling again.
                firedAt = isSecond ? -.infinity : t
                return isSecond ? .doubled : .fired
            }
            state = .spent
            return .cancelled
        case .spent:
            // Holding one key and tapping the other twice is a double press as well. Otherwise every
            // key of the chord must come up before it can be pressed again.
            if held == chord, soon, !chord.isEmpty { return arm(second: true) }
            if held.isDisjoint(with: chord) { state = .idle }
            return nil
        }
    }

    private mutating func arm(second: Bool) -> Event {
        state = .armed
        isSecond = second
        return .armed
    }

    /// A letter was typed, or a click landed, while the keys were down.
    public mutating func interrupted() -> Event? {
        // Keys pressed around a letter aren't two halves of anything.
        firedAt = -.infinity
        guard state == .armed else { return nil }
        state = .spent
        return .cancelled
    }

    /// The chord became a drag: the clip takes over, and letting go of the keys does nothing more.
    public mutating func consumed() {
        firedAt = -.infinity
        if state == .armed { state = .spent }
    }
}
