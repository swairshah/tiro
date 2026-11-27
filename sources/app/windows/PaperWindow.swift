import AppKit
import SwiftUI

/// A borderless window whose card is the whole window: moves by its background, closes on
/// Esc or its own cross.
@MainActor
final class PaperWindow: NSWindow {
    static let inset: CGFloat = 30
    var onVisibilityChange: (() -> Void)?

    init<Content: View>(title: String, size: CGSize, @ViewBuilder content: (_ close: @escaping () -> Void) -> Content) {
        let pad = Self.inset * 2
        super.init(contentRect: NSRect(x: 0, y: 0, width: size.width + pad, height: size.height + pad), styleMask: [.borderless], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovableByWindowBackground = true
        isReleasedWhenClosed = false
        level = .normal
        canHide = true
        hidesOnDeactivate = false
        self.title = title
        collectionBehavior = [.managed, .participatesInCycle]
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        let hosting = NSHostingView(rootView: content { [weak self] in self?.orderOut(nil) }
            .frame(width: size.width, height: size.height)
            .background(PaperCard(shape: shape))
            .clipShape(shape.inset(by: -Self.inset))
            .padding(Self.inset))
        hosting.sizingOptions = []
        contentView = hosting
        center()
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    override func cancelOperation(_ sender: Any?) { orderOut(nil) }

    override func orderOut(_ sender: Any?) {
        super.orderOut(sender)
        onVisibilityChange?()
    }

    func present() {
        let switching = NSApp.activationPolicy() != .regular
        if switching { NSApp.setActivationPolicy(.regular) }
        onVisibilityChange?()
        if switching {
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated {
                    NSApp.activate(ignoringOtherApps: true)
                    self?.makeKeyAndOrderFront(nil)
                }
            }
        } else {
            NSApp.activate(ignoringOtherApps: true)
            makeKeyAndOrderFront(nil)
        }
    }
}
