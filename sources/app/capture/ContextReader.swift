import AppKit
@preconcurrency import ApplicationServices
import TiroCore

/// What a page and its app say about themselves: the address, the title, what's selected, and the
/// page's text. Accessibility calls are IPC to another app and can take a while, so everything
/// here runs on its own queue and gives up in time.
enum ContextReader {
    struct Reading: Sendable {
        var source: NoteSource
        var selection: String?
        /// The thing's own text, where an interpreter could get it.
        var text: String?
    }

    private static let queue = DispatchQueue(label: "tiro.context", qos: .userInitiated)

    static func read(_ window: WindowInfo, askBrowser: Bool) async -> Reading {
        await withCheckedContinuation { done in
            queue.async { done.resume(returning: readNow(window, askBrowser: askBrowser)) }
        }
    }

    /// A reading already under way, or a new one.
    static func read(_ window: WindowInfo, glance: Task<Reading, Never>?) async -> Reading {
        if let glance { return await glance.value }
        return await read(window, askBrowser: Preferences.shared.askBrowser)
    }

    /// The text of the page in the window, in reading order.
    static func pageText(_ window: WindowInfo) async -> String? {
        await withCheckedContinuation { done in
            queue.async { done.resume(returning: textNow(window)) }
        }
    }

    /// The page in the window as HTML, rebuilt from what it tells Accessibility: what the browser
    /// shows, signed in and all, with no need to ask the browser for it.
    static func pageHTML(_ window: WindowInfo) async -> String? {
        await withCheckedContinuation { done in
            queue.async { done.resume(returning: htmlNow(window)) }
        }
    }

    // MARK: - Reading

    private static func readNow(_ info: WindowInfo, askBrowser: Bool) -> Reading {
        var reading = Reading(source: info.source, selection: nil)
        guard AXIsProcessTrusted(), !Privacy.isSecretive(bundle: info.bundle) else {
            finish(&reading, info, askBrowser: false)
            return reading
        }
        let app = element(pid: info.pid)
        let window = axWindow(of: app, matching: info)
        let web = window.flatMap(webArea)

        if let window {
            reading.source.window = string(window, kAXTitleAttribute) ?? info.title
            if let document = string(window, kAXDocumentAttribute), !document.isEmpty { reading.source.url = document }
        }
        if let web {
            if let url = url(web) { reading.source.url = url }
            if let title = string(web, kAXTitleAttribute) ?? string(web, kAXDescriptionAttribute), !title.isEmpty { reading.source.title = title }
        }
        reading.selection = selection(app: app, web: web)
        finish(&reading, info, askBrowser: askBrowser)
        if let bundle = info.bundle {
            let seen = AppWindow(pid: info.pid, bundle: bundle, title: reading.source.window ?? info.title, url: reading.source.url,
                                 labels: { window.map { texts(in: $0) } ?? [] }, values: { web.map { texts(in: $0, sliders: true) } ?? [] })
            if let found = Interpreters.interpret(seen) {
                reading.source.apply(found)
                reading.text = found.text
            }
        }
        return reading
    }

    private static func finish(_ reading: inout Reading, _ info: WindowInfo, askBrowser: Bool) {
        if Browsers.isBrowser(info.bundle) {
            if reading.source.url == nil, let bundle = info.bundle, let url = BrowserScript.url(bundle) { reading.source.url = url }
            if reading.source.url?.hasPrefix("http") == true { reading.source.kind = .web }
        }
        if let url = reading.source.url, let file = URL(string: url), file.isFileURL { reading.source.title = reading.source.title ?? file.lastPathComponent }
        Page.annotate(&reading.source)
        if askBrowser, reading.source.kind == .web, let bundle = info.bundle, let details = BrowserScript.details(bundle) {
            reading.source.author = details.author
            reading.source.published = details.published
            reading.source.summary = details.summary
            if reading.selection == nil { reading.selection = details.selection }
        }
        // An app whose window's title is just its own name says nothing about what was read.
        if reading.source.window == reading.source.app { reading.source.window = nil }
    }

    /// What's selected in the app: in the focused element, or in the page around it.
    private static func selection(app: AXUIElement, web: AXUIElement?) -> String? {
        var candidates: [AXUIElement] = []
        if let focused = copy(app, kAXFocusedUIElementAttribute).flatMap(asElement) {
            // Never out of a password box.
            if string(focused, kAXSubroleAttribute) == kAXSecureTextFieldSubrole as String { return nil }
            candidates.append(focused)
        }
        if let web { candidates.append(web) }
        for element in candidates {
            if let text = clean(string(element, kAXSelectedTextAttribute)) { return text }
            if let range = copy(element, "AXSelectedTextMarkerRange") {
                var value: AnyObject?
                if AXUIElementCopyParameterizedAttributeValue(element, "AXStringForTextMarkerRange" as CFString, range, &value) == .success,
                   let text = clean(value as? String) { return text }
            }
        }
        return nil
    }

    private static func clean(_ text: String?) -> String? {
        guard let text = text?.replacingOccurrences(of: "\u{FFFC}", with: "").trimmingCharacters(in: .whitespacesAndNewlines), text.count > 1 else { return nil }
        return String(text.replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression).prefix(6000))
    }

    // MARK: - Finding things

    private static func element(pid: pid_t) -> AXUIElement {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.4)
        return app
    }

    /// The accessibility window that is this window: same place, same size.
    private static func axWindow(of app: AXUIElement, matching info: WindowInfo) -> AXUIElement? {
        let windows = (copy(app, kAXWindowsAttribute) as? [AnyObject] ?? []).compactMap(asElement)
        func near(_ a: CGRect) -> Bool {
            abs(a.minX - info.frame.minX) < 3 && abs(a.minY - info.frame.minY) < 3 && abs(a.width - info.frame.width) < 3 && abs(a.height - info.frame.height) < 3
        }
        return windows.first { frame($0).map(near) ?? false }
            ?? copy(app, kAXFocusedWindowAttribute).flatMap(asElement)
            ?? windows.first
    }

    /// The biggest web page in the window. Breadth first: a page sits a few levels down, and
    /// toolbars and tab strips (which can be huge) are skipped.
    private static func webArea(in window: AXUIElement) -> AXUIElement? {
        let skip: Set<String> = ["AXToolbar", "AXTabGroup", "AXMenuBar", "AXMenu", "AXStaticText", "AXImage", "AXButton", "AXTextField", "AXRadioButton", "AXOutline", "AXTable"]
        let deadline = Date().addingTimeInterval(0.8)
        var level = [window], best: (AXUIElement, CGFloat)?, seen = 0
        for _ in 0..<18 where !level.isEmpty && best == nil {
            var next: [AXUIElement] = []
            for element in level {
                seen += 1
                if seen > 900 || Date() > deadline { return best?.0 }
                let role = string(element, kAXRoleAttribute) ?? ""
                if role == "AXWebArea" {
                    let size = frame(element).map { $0.width * $0.height } ?? 0
                    if best == nil || size > best!.1 { best = (element, size) }
                } else if !skip.contains(role) {
                    next += children(element)
                }
            }
            level = next
        }
        return best?.0
    }

    /// What the window's labels say, or (with `sliders`) what its sliders say they're at.
    private static func texts(in root: AXUIElement, sliders: Bool = false) -> [String] {
        let deadline = Date().addingTimeInterval(0.7)
        var out: [String] = [], queue = [root], i = 0
        while i < queue.count, i < 3500, out.count < 400, Date() < deadline {
            let element = queue[i]
            i += 1
            let role = string(element, kAXRoleAttribute) ?? ""
            if sliders {
                if role == kAXSliderRole as String {
                    out += ["AXValueDescription", kAXDescriptionAttribute, kAXTitleAttribute].compactMap { string(element, $0) }
                }
            } else if [kAXStaticTextRole, kAXButtonRole, kAXTextFieldRole].contains(role) {
                out += [kAXValueAttribute, kAXTitleAttribute, kAXDescriptionAttribute].compactMap { string(element, $0) }.filter { !$0.isEmpty && $0.count < 120 }
            }
            queue += children(element)
        }
        return out
    }

    // MARK: - The page's text

    private static func textNow(_ info: WindowInfo) -> String? {
        guard AXIsProcessTrusted(), !Privacy.isSecretive(bundle: info.bundle) else { return nil }
        let app = element(pid: info.pid)
        guard let window = axWindow(of: app, matching: info), let web = webArea(in: window) else { return nil }
        var walk = Walk(deadline: Date().addingTimeInterval(3))
        walk.visit(web, depth: 0)
        let text = walk.lines.joined(separator: "\n").replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression)
        return text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : text
    }

    private static func htmlNow(_ info: WindowInfo) -> String? {
        guard AXIsProcessTrusted(), !Privacy.isSecretive(bundle: info.bundle) else { return nil }
        let app = element(pid: info.pid)
        guard let window = axWindow(of: app, matching: info), let web = webArea(in: window) else { return nil }
        var walk = HTMLWalk(deadline: Date().addingTimeInterval(4))
        walk.visit(web, depth: 0)
        guard walk.length > 200 else { return nil }
        let title = (string(web, kAXTitleAttribute) ?? info.title ?? "").replacingOccurrences(of: "<", with: "&lt;")
        return "<!doctype html><html><head><title>\(title)</title></head><body>\(walk.html)</body></html>"
    }

    /// Rebuilds a page's HTML from its accessibility: headings, paragraphs, lists, quotes, links and
    /// pictures (with their addresses). Controls, menus and the site's own navigation are left out.
    private struct HTMLWalk {
        let deadline: Date
        var html = ""
        var nodes = 0
        var length = 0

        private static let skipped: Set<String> = [
            "AXButton", "AXTextField", "AXTextArea", "AXMenu", "AXMenuBar", "AXMenuButton", "AXPopUpButton", "AXCheckBox",
            "AXRadioButton", "AXComboBox", "AXSlider", "AXToolbar", "AXTabGroup", "AXSearchField", "AXDisclosureTriangle",
        ]
        private static let furniture: Set<String> = ["AXLandmarkNavigation", "AXLandmarkBanner", "AXLandmarkContentInfo", "AXLandmarkSearch", "AXLandmarkComplementary"]
        private static let tags: [String: String] = [
            "AXList": "ul", "AXListItem": "li", "AXBlockquote": "blockquote", "AXTable": "table", "AXRow": "tr", "AXCell": "td",
            "AXGroup": "div", "AXArticle": "article", "AXParagraph": "p", "AXDefinitionList": "dl",
        ]
        private static let attributes = [kAXRoleAttribute, kAXSubroleAttribute, kAXValueAttribute, kAXChildrenAttribute, "AXURL", kAXDescriptionAttribute] as CFArray

        mutating func visit(_ element: AXUIElement, depth: Int) {
            nodes += 1
            guard nodes < 9000, length < 120_000, depth < 70, Date() < deadline else { return }
            var values: CFArray?
            guard AXUIElementCopyMultipleAttributeValues(element, Self.attributes, [], &values) == .success,
                  let list = values as? [AnyObject], list.count == 6 else { return }
            let role = list[0] as? String ?? "", subrole = list[1] as? String ?? ""
            if Self.skipped.contains(role) || Self.furniture.contains(subrole) { return }
            let url = (list[4] as? URL)?.absoluteString ?? (list[4] as? String)
            switch role {
            case "AXStaticText":
                if let text = list[2] as? String { add(Self.escape(text)); length += text.count }
                return
            case "AXImage":
                // Pictures worth keeping: ones with an address, not icons drawn in CSS.
                if let url, url.hasPrefix("http") {
                    add("<img src=\"\(Self.escape(url))\" alt=\"\(Self.escape(list[5] as? String ?? ""))\">")
                }
                return
            default: break
            }
            let children = (list[3] as? [AnyObject] ?? []).compactMap(ContextReader.asElement)
            let open: String, close: String
            if role == "AXHeading" {
                let level = min(6, max(1, (list[2] as? NSNumber)?.intValue ?? 2))
                (open, close) = ("<h\(level)>", "</h\(level)>")
            } else if role == "AXLink", let url, url.hasPrefix("http") {
                (open, close) = ("<a href=\"\(Self.escape(url))\">", "</a>")
            } else if let tag = Self.tags[role] {
                (open, close) = ("<\(tag)>", "</\(tag)>")
            } else {
                (open, close) = ("", "")
            }
            add(open)
            for child in children { visit(child, depth: depth + 1) }
            add(close)
        }

        private mutating func add(_ s: String) { html += s }

        private static func escape(_ s: String) -> String {
            s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
        }
    }

    /// Reads a page in order: runs of text joined into lines, a new line for each block, headings marked.
    private struct Walk {
        let deadline: Date
        var lines: [String] = [""]
        var nodes = 0
        var length = 0

        private static let block: Set<String> = ["AXGroup", "AXHeading", "AXList", "AXRow", "AXCell", "AXTable", "AXArticle", "AXListItem", "AXBlockquote"]
        /// Page furniture that only makes noise in a search.
        private static let furniture: Set<String> = ["AXLandmarkNavigation", "AXLandmarkBanner", "AXLandmarkContentInfo"]
        private static let attributes = [kAXRoleAttribute, kAXSubroleAttribute, kAXValueAttribute, kAXChildrenAttribute] as CFArray

        mutating func visit(_ element: AXUIElement, depth: Int) {
            nodes += 1
            guard nodes < 6000, length < 60_000, depth < 60, Date() < deadline else { return }
            var values: CFArray?
            guard AXUIElementCopyMultipleAttributeValues(element, Self.attributes, [], &values) == .success,
                  let list = values as? [AnyObject], list.count == 4 else { return }
            let role = list[0] as? String ?? ""
            if Self.furniture.contains(list[1] as? String ?? "") { return }
            if role == "AXStaticText" {
                if let text = list[2] as? String { append(text) }
                return
            }
            let isBlock = Self.block.contains(role)
            if isBlock { newline() }
            if role == "AXHeading" { append("## ") }
            for child in (list[3] as? [AnyObject] ?? []) {
                if let child = ContextReader.asElement(child) { visit(child, depth: depth + 1) }
            }
            if isBlock { newline() }
        }

        private mutating func append(_ text: String) {
            lines[lines.count - 1] += text
            length += text.count
        }

        private mutating func newline() {
            let line = lines[lines.count - 1].trimmingCharacters(in: .whitespaces)
            // A heading with nothing in it leaves only its mark.
            if line == "##" { lines[lines.count - 1] = "" } else if !line.isEmpty { lines.append("") }
        }
    }

    // MARK: - Accessibility, shorter

    private static func copy(_ element: AXUIElement, _ attribute: String) -> AnyObject? {
        var value: AnyObject?
        return AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success ? value : nil
    }

    private static func string(_ element: AXUIElement, _ attribute: String) -> String? { copy(element, attribute) as? String }

    private static func url(_ element: AXUIElement) -> String? {
        let value = copy(element, kAXURLAttribute)
        guard let text = (value as? URL)?.absoluteString ?? (value as? String), let scheme = URL(string: text)?.scheme,
              ["http", "https", "file"].contains(scheme) else { return nil }
        return text
    }

    private static func children(_ element: AXUIElement) -> [AXUIElement] {
        (copy(element, kAXChildrenAttribute) as? [AnyObject] ?? []).compactMap(asElement)
    }

    fileprivate static func asElement(_ value: AnyObject) -> AXUIElement? {
        CFGetTypeID(value) == AXUIElementGetTypeID() ? (value as! AXUIElement) : nil
    }

    private static func frame(_ element: AXUIElement) -> CGRect? {
        guard let p = copy(element, kAXPositionAttribute), let s = copy(element, kAXSizeAttribute),
              CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID() else { return nil }
        var origin = CGPoint.zero, size = CGSize.zero
        guard AXValueGetValue(p as! AXValue, .cgPoint, &origin), AXValueGetValue(s as! AXValue, .cgSize, &size) else { return nil }
        return CGRect(origin: origin, size: size)
    }
}

/// Chromium and Electron apps build their page's accessibility tree only once something asks for
/// it. Asking takes them a second or two, so Tiro asks when they start rather than when you note.
@MainActor
enum WebAccessibility {
    private static var asked: Set<pid_t> = []
    private static var observer: NSObjectProtocol?

    static func start() {
        for app in NSWorkspace.shared.runningApplications { ask(app) }
        observer = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { MainActor.assumeIsolated { ask(app) } }
        }
    }

    private static func ask(_ app: NSRunningApplication) {
        guard app.activationPolicy == .regular, isChromium(app), asked.insert(app.processIdentifier).inserted else { return }
        let element = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(element, 0.25)
        for attribute in ["AXManualAccessibility", "AXEnhancedUserInterface"] {
            AXUIElementSetAttributeValue(element, attribute as CFString, kCFBooleanTrue)
        }
    }

    private static func isChromium(_ app: NSRunningApplication) -> Bool {
        if Browsers.isBrowser(app.bundleIdentifier) { return !Browsers.safari.contains(app.bundleIdentifier ?? "") }
        guard let frameworks = app.bundleURL?.appendingPathComponent("Contents/Frameworks"),
              let names = try? FileManager.default.contentsOfDirectory(atPath: frameworks.path) else { return false }
        return names.contains { $0.hasPrefix("Electron Framework") || $0.hasPrefix("Chromium Embedded Framework") }
    }
}

/// Asking a browser with AppleScript, for what accessibility doesn't say. The first time, macOS
/// asks whether Tiro may.
enum BrowserScript {
    struct Details: Decodable, Sendable {
        var author: String?
        var published: String?
        var summary: String?
        var selection: String?
    }

    static func url(_ bundle: String) -> String? {
        let what = Browsers.safari.contains(bundle) ? "URL of front document" : (Browsers.chromium.contains(bundle) ? "URL of active tab of front window" : nil)
        guard let what, let url = run("tell application id \"\(bundle)\" to return \(what)"), url.hasPrefix("http") || url.hasPrefix("file") else { return nil }
        return url
    }

    /// The page's own metadata. Fails quietly unless the browser allows JavaScript from Apple Events.
    static func details(_ bundle: String) -> Details? {
        let js = """
        (()=>{const m=(...n)=>{for(const k of n){const e=document.querySelector(`meta[name='${k}'],meta[property='${k}']`);if(e&&e.content)return e.content.trim().slice(0,400)}return null};\
        let a=m('author','article:author','citation_author','dc.creator','twitter:creator');if(a&&/^https?:/.test(a))a=null;\
        const t=document.querySelector('time[datetime]');\
        return JSON.stringify({author:a,published:m('article:published_time','citation_publication_date','date','dc.date','pubdate')||(t?t.getAttribute('datetime'):null),\
        summary:m('og:description','description','twitter:description'),selection:String(getSelection()).trim().slice(0,6000)||null})})()
        """
        let quoted = js.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let script: String
        if Browsers.safari.contains(bundle) {
            script = "tell application id \"\(bundle)\" to return do JavaScript \"\(quoted)\" in front document"
        } else if Browsers.chromium.contains(bundle) {
            script = "tell application id \"\(bundle)\" to return execute active tab of front window javascript \"\(quoted)\""
        } else {
            return nil
        }
        guard let json = run(script) else { return nil }
        return try? JSONDecoder().decode(Details.self, from: Data(json.utf8))
    }

    /// The page as the browser has it now: after its scripts ran, and signed in.
    static func html(_ bundle: String) -> String? {
        let js = "document.documentElement.outerHTML"
        if Browsers.safari.contains(bundle) {
            return run("tell application id \"\(bundle)\" to return do JavaScript \"\(js)\" in front document")
        }
        if Browsers.chromium.contains(bundle) {
            return run("tell application id \"\(bundle)\" to return execute active tab of front window javascript \"\(js)\"")
        }
        return nil
    }

    /// In a process of its own: AppleScript in-process wants the main thread, and may wait on a dialog.
    private static func run(_ source: String) -> String? {
        let process = Process(), out = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", "with timeout of 3 seconds\n\(source)\nend timeout"]
        process.standardOutput = out
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        DispatchQueue.global().asyncAfter(deadline: .now() + 20) { if process.isRunning { process.terminate() } }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return process.terminationStatus == 0 && !text.isEmpty && text != "missing value" ? text : nil
    }
}
