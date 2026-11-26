import AppKit
import SwiftUI

/// The box being drawn around a clip. Click-through: the mouse comes from `Gesture`.
@MainActor
final class ClipOverlay {
    @MainActor
    final class Model: ObservableObject {
        /// In the screen's own coordinates, top-left origin.
        @Published var rect: CGRect = .zero
        @Published var visible = false
    }

    private let model = Model()
    private var panel: NSPanel?
    private(set) var screen: NSScreen?
    private var start = CGPoint.zero

    func begin(at point: CGPoint) {
        guard let screen = NSScreen.containing(point) else { return }
        self.screen = screen
        start = point
        model.rect = .zero
        let panel = panel ?? makePanel()
        self.panel = panel
        panel.setFrame(screen.frame, display: true)
        panel.orderFrontRegardless()
        model.visible = true
    }

    func move(to point: CGPoint) {
        guard let screen else { return }
        let f = screen.frame
        let p = CGPoint(x: min(max(point.x, f.minX), f.maxX), y: min(max(point.y, f.minY), f.maxY))
        model.rect = CGRect(x: min(start.x, p.x) - f.minX, y: f.maxY - max(start.y, p.y), width: abs(p.x - start.x), height: abs(p.y - start.y))
    }

    /// Put the box away and say what it was drawn around (Core Graphics coordinates); nil if it
    /// was too small to be meant.
    func end() -> CGRect? {
        model.visible = false
        panel?.orderOut(nil)
        guard let screen, model.rect.width > 12, model.rect.height > 12 else { return nil }
        let origin = NSScreen.flip(CGPoint(x: screen.frame.minX, y: screen.frame.maxY))
        return model.rect.offsetBy(dx: origin.x, dy: origin.y)
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.level = .statusBar
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle, .transient]
        panel.sharingType = Debug.capturable ? .readOnly : .none
        let hosting = NSHostingView(rootView: ClipView(model: model))
        hosting.sizingOptions = []
        panel.contentView = hosting
        return panel
    }

    private struct ClipView: View {
        @ObservedObject var model: Model

        var body: some View {
            ZStack(alignment: .topLeading) {
                if model.visible, model.rect.width > 2 {
                    let hole = RoundedRectangle(cornerRadius: 6, style: .continuous)
                    Rectangle()
                        .fill(Theme.slate.opacity(0.16))
                        .overlay(alignment: .topLeading) {
                            hole.frame(width: model.rect.width, height: model.rect.height).offset(x: model.rect.minX, y: model.rect.minY).blendMode(.destinationOut)
                        }
                        .compositingGroup()
                    hole
                        .strokeBorder(.white.opacity(0.95), lineWidth: 2)
                        .overlay(hole.strokeBorder(.black.opacity(0.35), lineWidth: 0.5).padding(-0.5))
                        .shadow(color: .black.opacity(0.3), radius: 12, y: 6)
                        .frame(width: model.rect.width, height: model.rect.height)
                        .offset(x: model.rect.minX, y: model.rect.minY)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .ignoresSafeArea()
        }
    }
}
