import AppKit
import TiroCore

/// Listens for Tiro's gesture: hold the keys (Tiro appears), let go (a note), or drag first (a
/// clip). While the keys are down the mouse button belongs to Tiro, so the app underneath never
/// sees the click.
@MainActor
final class Gesture {
    var onArmed: (() -> Void)?
    /// The pointer moved while the keys are down.
    var onAim: ((CGPoint) -> Void)?
    var onCancelled: (() -> Void)?
    /// A note at this point (AppKit coordinates).
    var onNote: ((CGPoint) -> Void)?
    /// Pressed twice: save the one being taken.
    var onDouble: (() -> Void)?
    /// The press under way is the second of two.
    var isSecond: Bool { detector.isSecond }
    var onClipBegan: ((CGPoint) -> Void)?
    var onClipMoved: ((CGPoint) -> Void)?
    var onClipEnded: ((CGPoint) -> Void)?

    /// The pointer moved, buttons up, no keys held.
    var onMove: ((CGPoint) -> Void)?

    /// ⌘⇧4, taken from macOS, and so from whatever else watches for screenshots, while
    /// `takesScreenshots` says so. ⌘⇧3 stays macOS's.
    var onScreenshot: (() -> Void)?
    var takesScreenshots: () -> Bool = { false }
    /// ⌥4 (Hearsay's screenshot key) too.
    var takesOptionFour: () -> Bool = { false }

    private var detector = ChordDetector(chord: Preferences.shared.chord)
    private var monitors: [Any] = []
    private var tap: CFMachPort?
    private var dragging = false
    /// Paused while Settings records a new chord.
    var isPaused = false

    func start() {
        guard monitors.isEmpty else { return }
        let events: NSEvent.EventTypeMask = [.flagsChanged, .keyDown, .mouseMoved, .rightMouseDown, .scrollWheel]
        let handle: (NSEvent) -> Void = { [weak self] event in MainActor.assumeIsolated { self?.handle(event) } }
        monitors = [
            NSEvent.addGlobalMonitorForEvents(matching: events, handler: handle),
            NSEvent.addLocalMonitorForEvents(matching: events) { handle($0); return $0 },
        ].compactMap { $0 }
        installTap()
        installScreenshotTap()
    }

    func stop() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        tap = nil
    }

    func use(_ chord: ModifierKeys) { detector = ChordDetector(chord: chord) }

    private func handle(_ event: NSEvent) {
        guard !isPaused else { return }
        switch event.type {
        case .flagsChanged:
            react(detector.modifiers(ModifierKeys(flags: UInt64(event.modifierFlags.rawValue)), at: event.timestamp))
        case .keyDown:
            if dragging, event.keyCode == 53 { endDrag(cancelled: true) }
            react(detector.interrupted())
        case .mouseMoved:
            detector.isArmed ? onAim?(NSEvent.mouseLocation) : onMove?(NSEvent.mouseLocation)
        case .rightMouseDown:
            react(detector.interrupted())
        default:
            break
        }
    }

    private func react(_ event: ChordDetector.Event?) {
        switch event {
        case .armed:
            Debug.log("armed")
            onArmed?()
        case .fired:
            Debug.log("fired")
            onNote?(NSEvent.mouseLocation)
        case .doubled:
            Debug.log("doubled")
            onDouble?()
        case .cancelled: onCancelled?()
        case nil: break
        }
    }

    // MARK: - Esc, for a moment

    private var escapeTap: CFMachPort?
    private var escapeThen: (() -> Void)?
    private var escapeUntil: CFTimeInterval = 0

    /// For `seconds`, take the next esc from whatever app has the keyboard. Only that long: esc
    /// belongs to the page the rest of the time.
    func catchEscape(for seconds: TimeInterval, then: @escaping () -> Void) {
        escapeThen = then
        escapeUntil = CACurrentMediaTime() + seconds
        if escapeTap == nil { installEscapeTap() }
        if let escapeTap { CGEvent.tapEnable(tap: escapeTap, enable: true) }
        let until = escapeUntil
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
            MainActor.assumeIsolated { if self?.escapeUntil == until { self?.releaseEscape() } }
        }
    }

    func releaseEscape() {
        escapeThen = nil
        if let escapeTap { CGEvent.tapEnable(tap: escapeTap, enable: false) }
    }

    private func installEscapeTap() {
        let callback: CGEventTapCallBack = { _, type, event, refcon in
            guard let refcon, type == .keyDown else { return Unmanaged.passUnretained(event) }
            let gesture = Unmanaged<Gesture>.fromOpaque(refcon).takeUnretainedValue()
            let plain = event.flags.isDisjoint(with: [.maskCommand, .maskControl, .maskAlternate, .maskShift])
            let isEscape = event.getIntegerValueField(.keyboardEventKeycode) == 53 && plain
            return MainActor.assumeIsolated { isEscape && gesture.escaped() } ? nil : Unmanaged.passUnretained(event)
        }
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                          eventsOfInterest: 1 << CGEventType.keyDown.rawValue, callback: callback,
                                          userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
        escapeTap = tap
    }

    private func escaped() -> Bool {
        guard let then = escapeThen, CACurrentMediaTime() < escapeUntil else { return false }
        releaseEscape()
        DispatchQueue.main.async { MainActor.assumeIsolated { then() } }
        return true
    }

    // MARK: - Dragging

    private func installTap() {
        let mask: CGEventMask = [CGEventType.leftMouseDown, .leftMouseDragged, .leftMouseUp].reduce(0) { $0 | (1 << $1.rawValue) }
        let callback: CGEventTapCallBack = { _, type, event, refcon in
            guard let refcon else { return Unmanaged.passUnretained(event) }
            let gesture = Unmanaged<Gesture>.fromOpaque(refcon).takeUnretainedValue()
            return MainActor.assumeIsolated { gesture.tapped(type, event) } ? nil : Unmanaged.passUnretained(event)
        }
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask,
                                          callback: callback, userInfo: Unmanaged.passUnretained(self).toOpaque()) else {
            Debug.log("no event tap (accessibility=\(AXIsProcessTrusted()))")
            return
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        self.tap = tap
    }

    /// Whether Tiro takes the event for itself.
    private func tapped(_ type: CGEventType, _ event: CGEvent) -> Bool {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        case .leftMouseDown where detector.isArmed && !isPaused:
            detector.consumed()
            dragging = true
            let point = NSEvent.mouseLocation
            DispatchQueue.main.async { MainActor.assumeIsolated { self.onClipBegan?(point) } }
            return true
        case .leftMouseDragged where dragging:
            let point = NSEvent.mouseLocation
            DispatchQueue.main.async { MainActor.assumeIsolated { self.onClipMoved?(point) } }
            return true
        case .leftMouseUp where dragging:
            DispatchQueue.main.async { MainActor.assumeIsolated { self.endDrag(cancelled: false) } }
            return true
        default:
            return false
        }
    }

    // MARK: - Screenshot keys

    private var screenshotTap: CFMachPort?

    /// At the HID level, so the keys are gone before macOS's own screenshot shortcut sees them.
    private func installScreenshotTap() {
        let mask: CGEventMask = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue)
        let callback: CGEventTapCallBack = { _, type, event, refcon in
            guard let refcon else { return Unmanaged.passUnretained(event) }
            let gesture = Unmanaged<Gesture>.fromOpaque(refcon).takeUnretainedValue()
            return MainActor.assumeIsolated { gesture.screenshotKey(type, event) } ? nil : Unmanaged.passUnretained(event)
        }
        guard let tap = CGEvent.tapCreate(tap: .cghidEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask,
                                          callback: callback, userInfo: Unmanaged.passUnretained(self).toOpaque()) else {
            Debug.log("no screenshot-key tap (accessibility=\(AXIsProcessTrusted()))")
            return
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        Debug.log("screenshot-key tap on")
        screenshotTap = tap
    }

    private func screenshotKey(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let screenshotTap { CGEvent.tapEnable(tap: screenshotTap, enable: true) }
            return false
        }
        let flags = event.flags, code = event.getIntegerValueField(.keyboardEventKeycode)
        guard !isPaused, code == 21 else { return false }
        let commandShift = flags.contains([.maskCommand, .maskShift]) && flags.isDisjoint(with: [.maskControl, .maskAlternate])
        let option = flags.contains(.maskAlternate) && flags.isDisjoint(with: [.maskCommand, .maskShift, .maskControl])
        guard commandShift ? takesScreenshots() : (option && takesOptionFour()) else { return false }
        Debug.log("\(commandShift ? "⌘⇧4" : "⌥4") \(type == .keyDown ? "down" : "up")")
        if type == .keyDown, event.getIntegerValueField(.keyboardEventAutorepeat) == 0 {
            DispatchQueue.main.async { MainActor.assumeIsolated { self.onScreenshot?() } }
        }
        return true
    }

    private func endDrag(cancelled: Bool) {
        guard dragging else { return }
        dragging = false
        cancelled ? onCancelled?() : onClipEnded?(NSEvent.mouseLocation)
    }
}
