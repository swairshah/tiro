import AppKit
import SwiftUI

/// One key, or a word that stands for a gesture, on a small pale tile.
struct KeyChip: View {
    let label: String
    var pressed = false

    init(_ label: String, pressed: Bool = false) {
        self.label = label
        self.pressed = pressed
    }

    var body: some View {
        Text(label)
            .font(.system(size: 11.5, weight: .medium))
            .foregroundStyle(pressed ? Ink.buttonText : Ink.secondary)
            .padding(.horizontal, 6)
            .frame(minWidth: 22, minHeight: 22)
            .background(RoundedRectangle(cornerRadius: 6.5, style: .continuous).fill(pressed ? Ink.primary : Ink.fill))
            .offset(y: pressed ? 1 : 0)
            .fixedSize()
    }
}

struct KeyChips: View {
    let keys: [String]
    var pressed = false

    var body: some View {
        HStack(spacing: 3) { ForEach(keys, id: \.self) { KeyChip($0, pressed: pressed) } }
    }
}

/// The one dark button on a page: the thing to do next.
struct InkButton: View {
    let title: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Ink.buttonText)
                .padding(.horizontal, 13)
                .padding(.vertical, 5)
                .background(Capsule().fill(Ink.primary.opacity(hovering ? 0.82 : 1)))
                .contentShape(Capsule())
        }
        .buttonStyle(Press())
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
    }
}

/// A small pale pill: quiet at rest, a shade darker under the pointer.
struct QuietButton: View {
    let title: String
    var symbol: String?
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let symbol { Image(systemName: symbol).font(.system(size: 10.5, weight: .semibold)) }
                Text(title).font(.system(size: 12, weight: .medium))
            }
            .foregroundStyle(Ink.primary)
            .padding(.horizontal, 11)
            .padding(.vertical, 4.5)
            .background(Capsule().fill(hovering ? Ink.fillStrong : Ink.fill))
            .contentShape(Capsule())
        }
        .buttonStyle(Press())
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
    }
}

/// A symbol on a disc that only shows once hovered. The hit area is always the whole disc.
struct IconButton: View {
    let symbol: String
    let help: String
    var size: CGFloat = 28
    var glyph: CGFloat = 12
    var tint: Color = Ink.secondary
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: glyph, weight: .medium))
                .foregroundStyle(hovering ? Ink.primary : tint)
                .frame(width: size, height: size)
                .background(Circle().fill(Ink.fill.opacity(hovering ? 1 : 0)))
                .contentShape(Circle())
        }
        .buttonStyle(Press())
        .help(help)
        .accessibilityLabel(help)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
    }
}

/// Gives a little under the finger.
struct Press: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// A title, an optional explanation under it, and a switch on the right.
struct ToggleRow: View {
    let title: String
    var detail: String?
    @Binding var isOn: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            RowText(title: title, detail: detail)
            Spacer(minLength: 8)
            Toggle(title, isOn: $isOn).labelsHidden().toggleStyle(.switch).controlSize(.small).tint(Ink.primary)
        }
    }
}

struct RowText: View {
    let title: String
    var detail: String?
    /// A path: one line, the middle left out.
    var isPath = false

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(Ink.primary)
            if let detail {
                Text(detail).font(.system(size: 12)).lineSpacing(1.5).foregroundStyle(Ink.secondary)
                    .lineLimit(isPath ? 1 : nil).truncationMode(.middle).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// "Allowed" with a tick, or the button that gets there.
struct PermissionState: View {
    let granted: Bool
    let open: () -> Void

    var body: some View {
        if granted {
            HStack(spacing: 4) {
                Image(systemName: "checkmark").font(.system(size: 9.5, weight: .bold))
                Text("Allowed").font(.system(size: 12, weight: .medium))
            }
            .foregroundStyle(Ink.faint)
            .frame(height: 24)
        } else {
            InkButton(title: "Allow…", action: open)
        }
    }
}

/// Lays its subviews out in rows, wrapping when one would overflow.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews)
        return CGSize(width: proposal.width ?? rows.map(\.width).max() ?? 0,
                      height: rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews) {
            var x = bounds.minX
            for i in row.indices {
                let size = subviews[i].sizeThatFits(.unspecified)
                subviews[i].place(at: CGPoint(x: x, y: y + (row.height - size.height) / 2), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row { var indices: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(width: CGFloat, _ subviews: Subviews) -> [Row] {
        var rows = [Row()]
        for (i, subview) in subviews.enumerated() {
            let size = subview.sizeThatFits(.unspecified)
            if let last = rows.last, !last.indices.isEmpty, last.width + spacing + size.width > width { rows.append(Row()) }
            rows[rows.count - 1].width += (rows[rows.count - 1].indices.isEmpty ? 0 : spacing) + size.width
            rows[rows.count - 1].height = max(rows[rows.count - 1].height, size.height)
            rows[rows.count - 1].indices.append(i)
        }
        return rows.filter { !$0.indices.isEmpty }
    }
}

/// A part of a window that drags it.
struct WindowDragArea: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { DragView() }
    func updateNSView(_ view: NSView, context: Context) {}

    final class DragView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }
        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 2, window?.styleMask.contains(.titled) == true { window?.performZoom(nil) } else { window?.performDrag(with: event) }
        }
    }
}

/// A menu item that runs a closure.
final class ActionMenuItem: NSMenuItem {
    private let run: () -> Void

    init(_ title: String, enabled: Bool = true, _ run: @escaping () -> Void) {
        self.run = run
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
        isEnabled = enabled
    }

    required init(coder: NSCoder) { fatalError() }

    @objc private func fire() { run() }
}
