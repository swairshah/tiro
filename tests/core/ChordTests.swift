import Testing
@testable import TiroCore

@Suite struct ChordTests {
    let chord: ModifierKeys = [.rightShift, .rightOption]

    @Test func tapFiresOnceEitherOrder() {
        for order in [[ModifierKeys.rightShift, .rightOption], [.rightOption, .rightShift]] {
            var d = ChordDetector(chord: chord)
            #expect(d.modifiers(order[0], at: 0) == nil)
            #expect(d.modifiers(chord, at: 0) == .armed)
            #expect(d.modifiers(order[1], at: 0) == .fired)
            #expect(d.modifiers([], at: 0) == nil)
            // and again, later
            #expect(d.modifiers(order[0], at: 5) == nil)
            #expect(d.modifiers(chord, at: 5) == .armed)
            #expect(!d.isSecond)
            #expect(d.modifiers([], at: 5) == .fired)
        }
    }

    @Test func twiceQuicklyIsADouble() {
        var d = ChordDetector(chord: chord)
        _ = d.modifiers(chord, at: 0)
        #expect(d.modifiers([], at: 0.1) == .fired)
        #expect(d.modifiers(.rightShift, at: 0.25) == nil)
        #expect(d.modifiers(chord, at: 0.28) == .armed)
        #expect(d.isSecond)
        #expect(d.modifiers(.rightShift, at: 0.4) == .doubled)
        #expect(d.modifiers([], at: 0.42) == nil)
        // a third is a first again
        #expect(d.modifiers(chord, at: 0.5) == .armed)
        #expect(!d.isSecond)
        #expect(d.modifiers([], at: 0.6) == .fired)
    }

    @Test func holdingOneKeyAndTappingTheOtherTwiceIsADouble() {
        var d = ChordDetector(chord: chord)
        _ = d.modifiers(chord, at: 0)
        #expect(d.modifiers(.rightShift, at: 0.1) == .fired)
        #expect(d.modifiers(chord, at: 0.3) == .armed)
        #expect(d.modifiers(.rightShift, at: 0.4) == .doubled)
        #expect(d.modifiers([], at: 0.5) == nil)
    }

    @Test func slowlyTwiceIsTwoPresses() {
        var d = ChordDetector(chord: chord)
        _ = d.modifiers(chord, at: 0)
        _ = d.modifiers([], at: 0.1)
        #expect(d.modifiers(chord, at: 0.6) == .armed)
        #expect(d.modifiers([], at: 0.7) == .fired)
    }

    @Test func aLetterBetweenOrADragMeansNoDouble() {
        var d = ChordDetector(chord: chord)
        _ = d.modifiers(chord, at: 0)
        _ = d.modifiers([], at: 0.1)
        _ = d.interrupted()
        _ = d.modifiers(chord, at: 0.2)
        #expect(d.modifiers([], at: 0.3) == .fired)
        _ = d.modifiers(chord, at: 0.4)
        d.consumed()
        #expect(d.modifiers([], at: 0.5) == nil)
        _ = d.modifiers(chord, at: 0.6)
        #expect(d.modifiers([], at: 0.7) == .fired)
    }

    @Test func leftKeysDontCount() {
        var d = ChordDetector(chord: chord)
        #expect(d.modifiers([.leftShift, .rightOption], at: 0) == nil)
        #expect(d.modifiers([], at: 0) == nil)
    }

    @Test func typingCancels() {
        var d = ChordDetector(chord: chord)
        _ = d.modifiers(chord, at: 0)
        #expect(d.interrupted() == .cancelled)
        #expect(d.modifiers(.rightShift, at: 0) == nil)
        #expect(d.modifiers([], at: 0) == nil)
        #expect(d.modifiers(chord, at: 0) == .armed)
    }

    @Test func anotherModifierCancels() {
        var d = ChordDetector(chord: chord)
        _ = d.modifiers(chord, at: 0)
        #expect(d.modifiers(chord.union(.leftCommand), at: 0) == .cancelled)
        #expect(d.modifiers(chord, at: 0) == nil)
        #expect(d.modifiers([], at: 0) == nil)
    }

    @Test func arrivingWithExtraKeysNeverArms() {
        var d = ChordDetector(chord: chord)
        #expect(d.modifiers(.leftCommand, at: 0) == nil)
        #expect(d.modifiers(chord.union(.leftCommand), at: 0) == nil)
        #expect(d.modifiers(chord, at: 0) == nil)
        #expect(d.modifiers([], at: 0) == nil)
    }

    @Test func repressingOneKeyLaterWhileHoldingTheOtherDoesNothing() {
        var d = ChordDetector(chord: chord)
        _ = d.modifiers(chord, at: 0)
        #expect(d.modifiers(.rightShift, at: 0) == .fired)
        #expect(d.modifiers(chord, at: 2) == nil)
        #expect(d.modifiers(.rightShift, at: 2) == nil)
    }

    @Test func aDragUsesUpTheHold() {
        var d = ChordDetector(chord: chord)
        _ = d.modifiers(chord, at: 0)
        d.consumed()
        #expect(d.modifiers(.rightOption, at: 0) == nil)
        #expect(d.modifiers([], at: 0) == nil)
        #expect(d.interrupted() == nil)
    }

    @Test func readsDeviceBits() {
        // What a real right ⇧ + right ⌥ event carries: device bits plus the generic masks.
        let flags: UInt64 = 0x0002_0000 | 0x0008_0000 | 0x0100 | 0x04 | 0x40
        #expect(ModifierKeys(flags: flags) == chord)
        #expect(chord.names == ["right ⇧", "right ⌥"])
    }
}
