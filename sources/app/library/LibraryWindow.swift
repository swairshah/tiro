import AppKit
import SwiftUI
import TiroCore

struct LibraryView: View {
    @ObservedObject var model: LibraryModel
    let openSettings: () -> Void
    /// The open note's width, as last dragged; 0 until it is.
    @AppStorage("library.detailWidth") private var chosenWidth: Double = 0
    @State private var dragFrom: CGFloat?

    var body: some View {
        GeometryReader { geo in
            let room = geo.size.width - SidebarView.width
            let widest = max(360, room - 260)
            let detail = chosenWidth > 0 ? min(widest, max(340, chosenWidth)) : min(460, max(360, room * 0.46))
            HStack(spacing: 0) {
                SidebarView(model: model, openSettings: openSettings)
                ZStack(alignment: .trailing) {
                    StreamView(model: model, compact: model.open != nil)
                        // Beside an open note when there's room, under it when there isn't.
                        .padding(.trailing, model.open != nil && room - detail > 360 ? detail + 4 : 0)
                    if let note = model.open {
                        DetailView(note: note, model: model)
                            .id(note.id)
                            .frame(width: detail)
                            .overlay(alignment: .leading) {
                                ResizeHandle()
                                    .offset(x: -9)
                                    .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                                        .onChanged { drag in
                                            let from = dragFrom ?? detail
                                            dragFrom = from
                                            chosenWidth = Double(min(widest, max(340, from - drag.translation.width)))
                                        }
                                        .onEnded { _ in dragFrom = nil })
                                    .onTapGesture(count: 2) { withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { chosenWidth = 0 } }
                            }
                            .padding(.vertical, 14)
                            .padding(.trailing, 14)
                            .transition(.move(edge: .trailing).combined(with: .opacity))
                    }
                }
            }
        }
        .background(Ink.page)
        .overlay {
            if let url = model.enlarged {
                Lightbox(url: url) { withAnimation(.easeOut(duration: 0.18)) { model.enlarged = nil } }
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
            }
        }
        .overlay(alignment: .bottom) {
            if let undo = model.undo {
                HStack(spacing: 14) {
                    Text("Deleted “\(short(undo.note.headline))”").font(.system(size: 12.5)).foregroundStyle(.white)
                    Button("Undo") { model.undoDelete() }.buttonStyle(.plain).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(.white)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 9)
                .background(Capsule().fill(Ink.well))
                .shadow(color: .black.opacity(0.2), radius: 12, y: 6)
                .padding(.bottom, 22)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .ignoresSafeArea()
        .frame(minWidth: 860, minHeight: 560)
        .onReceive(model.keeper.$revision.dropFirst().receive(on: RunLoop.main)) { _ in model.reload() }
    }

    private func short(_ text: String) -> String { text.count > 36 ? text.prefix(35) + "…" : text }
}

/// The library's window: paper to the edges, with macOS's own buttons.
@MainActor
final class LibraryWindowController: NSObject, NSWindowDelegate {
    private let model: LibraryModel
    private let openSettings: () -> Void
    private var window: LibraryWindow?
    var onVisibilityChange: (() -> Void)?

    var isVisible: Bool { window?.isVisible == true }

    init(model: LibraryModel, openSettings: @escaping () -> Void) {
        self.model = model
        self.openSettings = openSettings
    }

    /// `quietly` shows it without taking over (for demos and tests).
    func show(quietly: Bool = false) {
        model.reload()
        let switching = !quietly && NSApp.activationPolicy() != .regular
        if switching { NSApp.setActivationPolicy(.regular) }
        if window == nil {
            let window = LibraryWindow(model: model)
            let hosting = NSHostingView(rootView: LibraryView(model: model, openSettings: openSettings))
            hosting.sizingOptions = []
            window.contentView = hosting
            window.delegate = self
            window.contentMinSize = NSSize(width: 860, height: 560)
            let visible = NSScreen.main?.visibleFrame.size ?? CGSize(width: 1440, height: 900)
            window.setContentSize(NSSize(width: min(1180, visible.width - 80), height: min(780, visible.height - 60)))
            window.center()
            window.setFrameAutosaveName("library")
            self.window = window
        }
        if quietly {
            window?.orderFront(nil)
        } else {
            // A normal macOS window worth ⌘-tabbing to and hiding behind other apps.
            if switching {
                DispatchQueue.main.async { [weak self] in
                    MainActor.assumeIsolated {
                        NSApp.activate(ignoringOtherApps: true)
                        self?.window?.makeKeyAndOrderFront(nil)
                    }
                }
            } else {
                NSApp.activate(ignoringOtherApps: true)
                window?.makeKeyAndOrderFront(nil)
            }
        }
    }

    func windowWillClose(_ notification: Notification) {
        model.show(nil)
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated { self?.onVisibilityChange?() }
        }
    }
}

final class LibraryWindow: NSWindow {
    private let model: LibraryModel

    init(model: LibraryModel) {
        self.model = model
        super.init(contentRect: NSRect(x: 0, y: 0, width: 1180, height: 780), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        title = "Tiro"
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isReleasedWhenClosed = false
        level = .normal
        canHide = true
        hidesOnDeactivate = false
        collectionBehavior = [.managed, .participatesInCycle]
        backgroundColor = Ink.pageNS
        tabbingMode = .disallowed
    }

    override func cancelOperation(_ sender: Any?) { _ = model.escape() }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        guard flags == .command else { return super.performKeyEquivalent(with: event) }
        switch event.charactersIgnoringModifiers?.lowercased() {
        case "f", "k": model.focusSearch += 1
        case "1": model.mode = .all
        case "2": model.mode = .day
        case "3": model.mode = .month
        case "t": model.today()
        case "[": model.step(-1)
        case "]": model.step(1)
        case "z" where model.undo != nil && !(firstResponder is NSTextView): model.undoDelete()
        case "\u{7F}": if let note = model.open, !(firstResponder is NSTextView) { model.delete(note) } else { return super.performKeyEquivalent(with: event) }
        default: return super.performKeyEquivalent(with: event)
        }
        return true
    }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 125: model.move(1)
        case 126: model.move(-1)
        case 123 where model.open == nil: model.step(-1)
        case 124 where model.open == nil: model.step(1)
        case 36: if let note = model.open { model.keeper.revisit(note) }
        case 53: _ = model.escape()
        default: super.keyDown(with: event)
        }
    }
}

/// The open note's left edge: drag to make it wider or narrower, double-click for the usual width.
private struct ResizeHandle: View {
    @State private var hovering = false

    var body: some View {
        ZStack {
            Capsule()
                .fill(Ink.faint.opacity(hovering ? 0.7 : 0))
                .frame(width: 3, height: 44)
        }
        .frame(width: 14)
        .frame(maxHeight: .infinity)
        .contentShape(Rectangle())
        .onHover { inside in
            hovering = inside
            inside ? NSCursor.resizeLeftRight.push() : NSCursor.pop()
        }
        .animation(.easeOut(duration: 0.15), value: hovering)
        .help("Drag to resize · double-click for the usual width")
    }
}
