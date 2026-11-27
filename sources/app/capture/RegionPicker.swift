import AppKit

/// ⌘⇧4 while a note's open: the screens dim, the pointer turns to a crosshair, and a box is
/// dragged around what's wanted, as with macOS's own. Esc, or a click without a drag, stops.
@MainActor
final class RegionPicker {
    private var panels: [SelectionPanel] = []
    private var done: ((CGRect?, NSScreen?) -> Void)?

    var isPicking: Bool { !panels.isEmpty }

    /// `then` gets what was drawn around, in Core Graphics coordinates, and its screen; nil if
    /// nothing was.
    func pick(then: @escaping (CGRect?, NSScreen?) -> Void) {
        guard panels.isEmpty else { return }
        done = then
        panels = NSScreen.screens.map { screen in
            let panel = SelectionPanel(screen: screen) { [weak self] rect in self?.finish(rect, on: screen) }
            panel.orderFrontRegardless()
            return panel
        }
        // The one under the pointer takes esc, without bringing Tiro forward.
        (panels.first { $0.frame.contains(NSEvent.mouseLocation) } ?? panels.first)?.makeKey()
        NSCursor.crosshair.push()
    }

    func cancel() { finish(nil, on: nil) }

    private func finish(_ rect: CGRect?, on screen: NSScreen?) {
        guard !panels.isEmpty else { return }
        panels.forEach { $0.orderOut(nil) }
        panels = []
        NSCursor.pop()
        let done = done
        self.done = nil
        guard let rect, let screen else { return done?(nil, nil) ?? () }
        // Screen-local (bottom-left) to Core Graphics (top-left of the main screen).
        let global = rect.offsetBy(dx: screen.frame.minX, dy: screen.frame.minY)
        let topLeft = NSScreen.flip(CGPoint(x: global.minX, y: global.maxY))
        done?(CGRect(origin: topLeft, size: global.size), screen)
    }
}

private final class SelectionPanel: NSPanel {
    init(screen: NSScreen, done: @escaping (CGRect?) -> Void) {
        super.init(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .screenSaver
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        sharingType = Debug.capturable ? .readOnly : .none
        setFrame(screen.frame, display: false)
        contentView = SelectionView(frame: NSRect(origin: .zero, size: screen.frame.size), done: done)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

private final class SelectionView: NSView {
    private let done: (CGRect?) -> Void
    private var start: CGPoint?
    private var rect: CGRect = .zero

    init(frame: NSRect, done: @escaping (CGRect?) -> Void) {
        self.done = done
        super.init(frame: frame)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }

    override func mouseDown(with event: NSEvent) {
        start = convert(event.locationInWindow, from: nil)
        rect = .zero
        window?.makeKey()
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start else { return }
        let p = convert(event.locationInWindow, from: nil)
        let x = min(max(p.x, 0), bounds.maxX), y = min(max(p.y, 0), bounds.maxY)
        rect = CGRect(x: min(start.x, x), y: min(start.y, y), width: abs(x - start.x), height: abs(y - start.y))
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        start = nil
        done(rect.width > 8 && rect.height > 8 ? rect : nil)
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { done(nil) } else { super.keyDown(with: event) }
    }

    override func rightMouseDown(with event: NSEvent) { done(nil) }

    override func draw(_ dirtyRect: NSRect) {
        let dim = NSBezierPath(rect: bounds)
        if rect.width > 1 {
            dim.append(NSBezierPath(roundedRect: rect, xRadius: 4, yRadius: 4).reversed)
        }
        NSColor(calibratedRed: 0.12, green: 0.14, blue: 0.2, alpha: rect.width > 1 ? 0.32 : 0.14).setFill()
        dim.fill()
        guard rect.width > 1 else { return }
        let box = NSBezierPath(roundedRect: rect, xRadius: 4, yRadius: 4)
        box.lineWidth = 2
        NSColor.white.withAlphaComponent(0.95).setStroke()
        box.stroke()
        // How big, beside the corner being dragged.
        let label = "\(Int(rect.width)) × \(Int(rect.height))" as NSString
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium),
            .foregroundColor: NSColor.white,
        ]
        let size = label.size(withAttributes: attributes)
        var spot = CGPoint(x: rect.maxX + 8, y: rect.minY - size.height - 10)
        if spot.x + size.width + 12 > bounds.maxX { spot.x = rect.maxX - size.width - 12 }
        if spot.y < 4 { spot.y = rect.minY + 6 }
        let plate = NSBezierPath(roundedRect: CGRect(x: spot.x - 6, y: spot.y - 2, width: size.width + 12, height: size.height + 4), xRadius: 5, yRadius: 5)
        NSColor.black.withAlphaComponent(0.62).setFill()
        plate.fill()
        label.draw(at: spot, withAttributes: attributes)
    }
}
