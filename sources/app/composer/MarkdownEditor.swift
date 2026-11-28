import AppKit
import SwiftUI
import TiroCore

/// Plain text that styles its own Markdown as you type (markers stay, dimmed). After Fairy
/// Cursor's editor (MIT, © 2026 Rima Cao), with tags, a placeholder and a height of its own.
struct MarkdownEditor: NSViewRepresentable {
    @Binding var text: String
    var placeholder = ""
    var size: CGFloat = 14
    var focused = false
    /// Return submits and ⇧return starts a line, rather than the other way about.
    var returnSubmits = false
    /// How tall the text wants to be, as it changes.
    var onHeight: ((CGFloat) -> Void)?
    /// Where the caret is, 0…1 across the line (Tiro's eyes follow it).
    var onCaret: ((CGFloat) -> Void)?
    var onSubmit: (() -> Void)?
    var onCancel: (() -> Void)?
    /// A picture on the clipboard, when there's no text there.
    var onPasteImage: ((CGImage) -> Void)?
    /// ⌘Z, before the text's own undo. True if that was it.
    var onUndo: (() -> Bool)?

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.contentView.drawsBackground = false

        let view = NoteTextView(frame: NSRect(origin: .zero, size: scroll.contentSize))
        view.minSize = .zero
        view.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        view.isVerticallyResizable = true
        view.isHorizontallyResizable = false
        view.autoresizingMask = [.width]
        view.textContainer?.widthTracksTextView = true
        view.textContainer?.lineFragmentPadding = 2
        view.textContainerInset = NSSize(width: 0, height: 4)
        view.delegate = context.coordinator
        view.drawsBackground = false
        view.isRichText = false
        view.importsGraphics = false
        view.allowsUndo = true
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.isAutomaticTextReplacementEnabled = false
        view.insertionPointColor = Ink.wellNS
        view.linkTextAttributes = [.foregroundColor: Ink.accentNS, .cursor: NSCursor.pointingHand]
        view.placeholder = placeholder
        view.styler = MarkdownStyler(size: size)
        view.string = text
        view.restyle()
        scroll.documentView = view
        if focused { DispatchQueue.main.async { view.window?.makeFirstResponder(view) } }
        DispatchQueue.main.async { context.coordinator.report(view) }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let view = scroll.documentView as? NoteTextView else { return }
        if view.placeholder != placeholder {
            view.placeholder = placeholder
            view.needsDisplay = true
        }
        guard view.string != text, !view.hasMarkedText() else { return }
        view.string = text
        view.restyle()
        context.coordinator.report(view)
    }

    final class NoteTextView: NSTextView {
        var placeholder = ""
        var styler = MarkdownStyler(size: 14)
        var onCommand: ((Selector) -> Bool)?
        var onPasteImage: ((CGImage) -> Void)?
        var onUndo: (() -> Bool)?

        override func paste(_ sender: Any?) {
            let board = NSPasteboard.general
            if let onPasteImage, board.string(forType: .string) == nil, let image = NSImage(pasteboard: board)?.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                return onPasteImage(image)
            }
            pasteAsPlainText(sender)
        }

        func restyle() {
            guard let storage = textStorage else { return }
            styler.apply(to: storage)
            typingAttributes = styler.base
        }

        override func viewDidChangeEffectiveAppearance() {
            super.viewDidChangeEffectiveAppearance()
            insertionPointColor = Ink.wellNS
            linkTextAttributes = [.foregroundColor: Ink.accentNS, .cursor: NSCursor.pointingHand]
            restyle()
            needsDisplay = true
        }

        /// In a panel that doesn't activate the app there's no Edit menu to answer these.
        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            guard event.type == .keyDown, window?.firstResponder === self else { return super.performKeyEquivalent(with: event) }
            let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
            switch (flags, event.charactersIgnoringModifiers?.lowercased() ?? "") {
            case ([.command], "c"): copy(nil)
            case ([.command], "x"): cut(nil)
            case ([.command], "v"): paste(nil)
            case ([.command], "a"): selectAll(nil)
            case ([.command], "z"): if onUndo?() != true { undoManager?.undo() }
            case ([.command, .shift], "z"): undoManager?.redo()
            case ([.command], "\r"): return onCommand?(#selector(insertNewlineIgnoringFieldEditor(_:))) ?? false
            default: return super.performKeyEquivalent(with: event)
            }
            return true
        }

        /// A rounded block behind each code block, the width of the text.
        override func drawBackground(in rect: NSRect) {
            super.drawBackground(in: rect)
            guard let storage = textStorage, let manager = layoutManager, let container = textContainer else { return }
            let origin = textContainerOrigin, width = container.size.width - container.lineFragmentPadding * 2
            storage.enumerateAttribute(MarkdownStyler.codeBlock, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
                guard value != nil else { return }
                let glyphs = manager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
                var box = manager.boundingRect(forGlyphRange: glyphs, in: container)
                box.origin.x = container.lineFragmentPadding
                box.size.width = width
                box = box.offsetBy(dx: origin.x, dy: origin.y).insetBy(dx: 0, dy: -2)
                guard box.intersects(rect) else { return }
                Theme.slateNS.withAlphaComponent(0.08).setFill()
                NSBezierPath(roundedRect: box, xRadius: 7, yRadius: 7).fill()
            }
        }

        override func draw(_ dirtyRect: NSRect) {
            super.draw(dirtyRect)
            guard string.isEmpty, !placeholder.isEmpty else { return }
            var attributes = styler.base
            attributes[.foregroundColor] = Theme.mutedNS.withAlphaComponent(0.55)
            (placeholder as NSString).draw(at: NSPoint(x: textContainerInset.width + (textContainer?.lineFragmentPadding ?? 0) + 3, y: textContainerInset.height), withAttributes: attributes)
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: MarkdownEditor

        init(_ parent: MarkdownEditor) { self.parent = parent }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NoteTextView else { return }
            if !view.hasMarkedText() { view.restyle() }
            view.needsDisplay = true
            parent.text = view.string
            report(view)
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard let view = notification.object as? NoteTextView else { return }
            report(view)
        }

        func report(_ view: NoteTextView) {
            view.onPasteImage = parent.onPasteImage
            view.onUndo = parent.onUndo
            view.onCommand = { [weak self] _ in
                self?.parent.onSubmit?()
                return self?.parent.onSubmit != nil
            }
            if let manager = view.layoutManager, let container = view.textContainer {
                manager.ensureLayout(for: container)
                parent.onHeight?(manager.usedRect(for: container).height + view.textContainerInset.height * 2)
            }
            if let onCaret = parent.onCaret, let window = view.window {
                let rect = view.firstRect(forCharacterRange: view.selectedRange(), actualRange: nil)
                let x = view.convert(window.convertPoint(fromScreen: rect.origin), from: nil).x
                onCaret(view.bounds.width > 0 ? min(1, max(0, x / view.bounds.width)) : 0)
            }
        }

        func textView(_ view: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.cancelOperation(_:)):
                parent.onCancel?()
                return parent.onCancel != nil
            case #selector(NSResponder.insertNewline(_:)):
                // In a code block return is a new line; ⌘return still keeps the note.
                if Self.inCode(view) {
                    view.insertText("\n", replacementRange: view.selectedRange())
                    return true
                }
                if parent.returnSubmits, !(NSApp.currentEvent?.modifierFlags.contains(.shift) ?? false) {
                    parent.onSubmit?()
                    return true
                }
                return continueList(in: view)
            default:
                return false
            }
        }

        private static func inCode(_ view: NSTextView) -> Bool {
            let caret = view.selectedRange().location
            return MarkdownStyler.fences(in: view.string).contains { fence in
                caret >= NSMaxRange(fence.open) && caret <= NSMaxRange(fence.whole) && (fence.close.map { caret <= $0.location } ?? true)
            }
        }

        private static let item = try! NSRegularExpression(pattern: #"^([ \t]*)(?:([-*+])[ \t]+\[[ xX]\]|([-*+])|(\d+)([.)]))[ \t]+(.*)$"#)

        /// Return in a list starts the next item; on an empty item it ends the list.
        private func continueList(in view: NSTextView) -> Bool {
            let string = view.string as NSString
            let selection = view.selectedRange()
            guard selection.length == 0 else { return false }
            let start = string.lineRange(for: NSRange(location: selection.location, length: 0)).location
            let head = string.substring(with: NSRange(location: start, length: selection.location - start)) as NSString
            guard let m = Self.item.firstMatch(in: head as String, range: NSRange(location: 0, length: head.length)) else { return false }
            func group(_ i: Int) -> String? { m.range(at: i).location == NSNotFound ? nil : head.substring(with: m.range(at: i)) }
            if (group(6) ?? "").trimmingCharacters(in: .whitespaces).isEmpty {
                view.insertText("", replacementRange: NSRange(location: start, length: selection.location - start))
                return true
            }
            let marker: String
            if let bullet = group(2) { marker = "\(bullet) [ ] " }
            else if let bullet = group(3) { marker = "\(bullet) " }
            else { marker = "\((Int(group(4) ?? "") ?? 0) + 1)\(group(5) ?? ".") " }
            view.insertText("\n" + (group(1) ?? "") + marker, replacementRange: selection)
            return true
        }
    }
}

/// Markdown styling over plain text (notes are short, so all of it each time).
struct MarkdownStyler {
    let size: CGFloat

    static func font(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> NSFont {
        let name = weight == .semibold ? "Barlow-SemiBold" : (weight == .medium ? "Barlow-Medium" : "Barlow-Regular")
        return NSFont(name: name, size: size) ?? .systemFont(ofSize: size, weight: weight)
    }

    /// Code, in Google Sans Code (bundled), or the system's monospace without it.
    static func code(_ size: CGFloat) -> NSFont {
        NSFont(name: "GoogleSansCode-Regular", size: size) ?? .monospacedSystemFont(ofSize: size, weight: .regular)
    }

    /// Marks the text of a fenced code block, for the view to draw its block behind.
    static let codeBlock = NSAttributedString.Key("tiro.codeBlock")

    private static let codeParagraph: NSParagraphStyle = {
        let p = NSMutableParagraphStyle()
        p.lineSpacing = 1.5
        p.firstLineHeadIndent = 10
        p.headIndent = 10
        p.tailIndent = -10
        return p
    }()

    /// ```fenced``` blocks, the one still being written running to the end.
    static func fences(in string: String) -> [(whole: NSRange, open: NSRange, close: NSRange?)] {
        let ns = string as NSString
        var out: [(NSRange, NSRange, NSRange?)] = []
        var open: NSRange?
        ns.enumerateSubstrings(in: NSRange(location: 0, length: ns.length), options: [.byLines, .substringNotRequired]) { _, line, _, _ in
            guard ns.substring(with: line).trimmingCharacters(in: .whitespaces).hasPrefix("```") else { return }
            if let start = open {
                out.append((NSRange(location: start.location, length: NSMaxRange(line) - start.location), start, line))
                open = nil
            } else {
                open = line
            }
        }
        if let start = open { out.append((NSRange(location: start.location, length: ns.length - start.location), start, nil)) }
        return out
    }

    private static let paragraph: NSParagraphStyle = {
        let p = NSMutableParagraphStyle()
        p.lineSpacing = 2
        p.paragraphSpacing = 3
        return p
    }()

    var base: [NSAttributedString.Key: Any] {
        [.font: Self.font(size), .foregroundColor: Theme.textNS, .paragraphStyle: Self.paragraph]
    }

    private static func regex(_ pattern: String) -> NSRegularExpression { try! NSRegularExpression(pattern: pattern, options: [.anchorsMatchLines]) }
    private static let heading = regex(#"^(#{1,3}[ \t]+)(.+)$"#)
    private static let quote = regex(#"^(>[ \t]?)(.*)$"#)
    private static let task = regex(#"^([ \t]*[-*+][ \t]+\[([ xX])\])[ \t]+(.*)$"#)
    private static let bullet = regex(#"^[ \t]*([-*+]|\d+[.)])[ \t]+"#)
    private static let code = regex(#"(`)([^`\n]+)(`)"#)
    private static let bold = regex(#"(\*\*|__)(?=\S)(.+?)(?<=\S)(\1)"#)
    private static let italic = regex(#"(?<![*\w])([*_])(?=[^\s*_])([^*_\n]+?)(?<=\S)(\1)(?![*\w])"#)
    private static let strike = regex(#"(~~)(?=\S)(.+?)(?<=\S)(~~)"#)
    private static let link = regex(#"(\[)([^\]\n]+)(\]\(([^)\s]+)\))"#)
    private static let address = regex(#"(?<![(\[<])\bhttps?://[^\s)>\]]+"#)

    func apply(to storage: NSTextStorage) {
        let string = storage.string, ns = string as NSString
        let full = NSRange(location: 0, length: ns.length)
        let muted = Theme.mutedNS, mark = muted.withAlphaComponent(0.5), accent = Ink.accentNS

        func each(_ regex: NSRegularExpression, _ body: (NSTextCheckingResult) -> Void) {
            regex.enumerateMatches(in: string, range: full) { m, _, _ in if let m { body(m) } }
        }
        func dim(_ range: NSRange) { if range.location != NSNotFound, range.length > 0 { storage.addAttribute(.foregroundColor, value: mark, range: range) } }

        storage.beginEditing()
        storage.setAttributes(base, range: full)
        each(Self.heading) { m in
            let level = ns.substring(with: m.range(at: 1)).filter { $0 == "#" }.count
            storage.addAttribute(.font, value: Self.font(size + [5, 3, 1.5][level - 1], .semibold), range: m.range(at: 2))
            dim(m.range(at: 1))
        }
        each(Self.quote) { m in
            storage.addAttributes([.foregroundColor: muted, .obliqueness: 0.12], range: m.range(at: 2))
            dim(m.range(at: 1))
        }
        each(Self.bullet) { m in storage.addAttributes([.foregroundColor: muted, .font: Self.font(size, .semibold)], range: m.range(at: 1)) }
        each(Self.task) { m in
            let done = ns.substring(with: m.range(at: 2)) != " "
            storage.addAttributes([.foregroundColor: done ? accent : muted, .font: Self.font(size, .medium)], range: m.range(at: 1))
            if done { storage.addAttributes([.foregroundColor: muted, .strikethroughStyle: NSUnderlineStyle.single.rawValue], range: m.range(at: 3)) }
        }
        each(Self.bold) { m in
            storage.enumerateAttribute(.font, in: m.range(at: 2)) { value, run, _ in
                storage.addAttribute(.font, value: Self.font((value as? NSFont)?.pointSize ?? size, .semibold), range: run)
            }
            dim(m.range(at: 1)); dim(m.range(at: 3))
        }
        each(Self.italic) { m in
            storage.addAttribute(.obliqueness, value: 0.14, range: m.range(at: 2))
            dim(m.range(at: 1)); dim(m.range(at: 3))
        }
        each(Self.strike) { m in
            storage.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: m.range(at: 2))
            dim(m.range(at: 1)); dim(m.range(at: 3))
        }
        each(Self.code) { m in
            storage.addAttributes([.font: Self.code(size - 1.5),
                                   .backgroundColor: Theme.slateNS.withAlphaComponent(0.10)], range: m.range(at: 2))
            dim(m.range(at: 1)); dim(m.range(at: 3))
        }
        each(Self.link) { m in
            if let url = URL(string: ns.substring(with: m.range(at: 4))) { storage.addAttribute(.link, value: url, range: m.range(at: 2)) }
            dim(m.range(at: 1)); dim(m.range(at: 3))
        }
        each(Self.address) { m in
            if let url = URL(string: ns.substring(with: m.range)) { storage.addAttribute(.link, value: url, range: m.range) }
        }
        for range in Tags.ranges(in: string) {
            storage.addAttributes([.foregroundColor: accent, .font: Self.font(size, .medium)], range: range)
        }
        // Inside a code block nothing is Markdown: it's set as it was typed, in its block.
        for fence in Self.fences(in: string) {
            storage.setAttributes([.font: Self.code(size - 1), .foregroundColor: Theme.textNS, .paragraphStyle: Self.codeParagraph, Self.codeBlock: true],
                                  range: fence.whole)
            dim(fence.open)
            if let close = fence.close { dim(close) }
        }
        storage.endEditing()
    }
}
