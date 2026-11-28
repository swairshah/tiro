import ImageIO
import SwiftUI
import TiroCore

/// A site's initial on a tile of its own colour, or the app's icon.
struct PlaceIcon: View {
    let kind: NoteSource.Kind
    let name: String
    var host: String?
    var bundle: String?
    var size: CGFloat = 16

    init(source: NoteSource, size: CGFloat = 16) {
        kind = source.kind
        name = source.place
        host = source.host
        bundle = source.bundle
        self.size = size
    }

    init(place: Place, size: CGFloat = 16) {
        kind = place.kind
        name = place.name
        host = place.host
        bundle = place.bundle
        self.size = size
    }

    var body: some View {
        Group {
            switch kind {
            case .web:
                if let host, !host.isEmpty {
                    // Twitter with its bird, as it was.
                    SiteFavicon(host: Page.isTwitter(host: host) ? Favicons.twitterBird : host, size: size) { Tile(text: initial, hue: hue, size: size) }
                } else {
                    Tile(text: initial, hue: hue, size: size)
                }
            case .app:
                if let icon = AppIcons.icon(bundle: bundle) { Image(nsImage: icon).resizable().interpolation(.high) } else { Tile(text: initial, hue: hue, size: size) }
            case .desktop:
                Image(systemName: "desktopcomputer").font(.system(size: size * 0.75, weight: .medium)).foregroundStyle(Ink.secondary)
            case .manual:
                DropMarkShape().fill(Ink.well).padding(size * 0.08)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private var initial: String { String((name.first { $0.isLetter || $0.isNumber }) ?? "•").uppercased() }

    /// Always the same for the same place.
    private var hue: Double {
        var hash: UInt64 = 5381
        for byte in (host ?? name).utf8 { hash = hash &* 33 &+ UInt64(byte) }
        return Double(hash % 360) / 360
    }

    private struct Tile: View {
        let text: String
        let hue: Double
        let size: CGFloat
        @Environment(\.colorScheme) private var scheme

        var body: some View {
            let bg = scheme == .dark
                ? Color(hue: hue, saturation: 0.35, brightness: 0.26)
                : Color(hue: hue, saturation: 0.17, brightness: 0.95)
            let fg = scheme == .dark
                ? Color(hue: hue, saturation: 0.45, brightness: 0.88)
                : Color(hue: hue, saturation: 0.55, brightness: 0.48)
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                .fill(bg)
                .overlay(Text(text).font(.system(size: size * 0.6, weight: .bold, design: .rounded)).foregroundStyle(fg))
        }
    }
}

/// Memory- and disk-cached website favicons.
@MainActor
final class Favicons {
    static let shared = Favicons()
    private let cache = NSCache<NSString, NSImage>()
    private var inflight: [String: Task<NSImage?, Never>] = [:]
    private var missed: Set<String> = []
    private let directory: URL

    init() {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory
        directory = base.appendingPathComponent("com.swair.tiro/favicons", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    /// Stands for x.com and twitter.com: the bird Twitter still serves, not the X it shows now.
    static let twitterBird = "twitter.bird"

    func cached(_ host: String) -> NSImage? {
        if let hit = cache.object(forKey: host as NSString) { return hit }
        let file = fileURL(for: host)
        if let image = NSImage(contentsOf: file), image.size.width >= 8 {
            cache.setObject(image, forKey: host as NSString)
            return image
        }
        return nil
    }

    func load(_ host: String) async -> NSImage? {
        if let hit = cached(host) { return hit }
        if missed.contains(host) { return nil }
        if let task = inflight[host] { return await task.value }
        let file = fileURL(for: host)
        let task = Task<NSImage?, Never> {
            let encoded = host.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? host
            let candidates = host == Self.twitterBird ? [URL(string: "https://abs.twimg.com/favicons/twitter.2.ico")].compactMap { $0 } : [
                URL(string: "https://www.google.com/s2/favicons?domain=\(encoded)&sz=64"),
                URL(string: "https://\(host)/favicon.ico"),
            ].compactMap { $0 }
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = 6
            let session = URLSession(configuration: config)
            for url in candidates {
                guard let (data, response) = try? await session.data(from: url),
                      let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                      let image = NSImage(data: data), image.size.width >= 8 else { continue }
                if let tiff = image.tiffRepresentation,
                   let rep = NSBitmapImageRep(data: tiff),
                   let png = rep.representation(using: .png, properties: [:]) {
                    try? png.write(to: file, options: .atomic)
                }
                return image
            }
            return nil
        }
        inflight[host] = task
        let result = await task.value
        inflight[host] = nil
        if let result {
            cache.setObject(result, forKey: host as NSString)
        } else {
            missed.insert(host)
        }
        return result
    }

    private func fileURL(for host: String) -> URL {
        let safe = host.lowercased().replacingOccurrences(of: #"[^a-z0-9.-]"#, with: "_", options: .regularExpression)
        return directory.appendingPathComponent("\(safe).png")
    }
}

private struct SiteFavicon<Fallback: View>: View {
    let host: String
    let size: CGFloat
    @ViewBuilder let fallback: () -> Fallback
    @State private var image: NSImage?

    var body: some View {
        Group {
            if let image = image ?? Favicons.shared.cached(host) {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
            } else {
                fallback()
            }
        }
        .task(id: host) {
            guard Favicons.shared.cached(host) == nil else { return }
            if let loaded = await Favicons.shared.load(host) {
                withAnimation(.easeOut(duration: 0.15)) { image = loaded }
            }
        }
    }
}

/// The pencil mark as a flat silhouette with ferrule and collar cutouts.
struct DropMarkShape: Shape {
    func path(in rect: CGRect) -> Path {
        let body = DropMark.path(DropMark.body(), fitting: rect)
        let cutouts = DropMark.path(DropMark.monochromeCutouts(), fitting: rect)
        return Path(body.subtracting(cutouts))
    }
}

/// Pictures read off the main thread at the size they're shown, and kept a while.
@MainActor
final class Thumbnails {
    static let shared = Thumbnails()
    private let cache = NSCache<NSString, NSImage>()

    init() { cache.totalCostLimit = 160_000_000 }

    func cached(_ url: URL, _ pixels: Int) -> NSImage? { cache.object(forKey: "\(pixels) \(url.path)" as NSString) }

    func load(_ url: URL, _ pixels: Int) async -> NSImage? {
        if let hit = cached(url, pixels) { return hit }
        let image = await Task.detached(priority: .userInitiated) { () -> CGImage? in
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: pixels,
                kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceShouldCacheImmediately: true,
            ]
            return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        }.value
        guard let image else { return nil }
        let result = NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
        cache.setObject(result, forKey: "\(pixels) \(url.path)" as NSString, cost: image.width * image.height * 4)
        return result
    }
}

/// A picture from a note's folder.
struct Picture<Content: View>: View {
    let url: URL
    let pixels: Int
    @ViewBuilder let content: (NSImage) -> Content
    @State private var image: NSImage?

    var body: some View {
        Group {
            if let image = image ?? Thumbnails.shared.cached(url, pixels) { content(image) } else { Color.clear }
        }
        .task(id: url) {
            // The note may be saved a moment before its picture is.
            for wait in [0, 250, 800, 2000] {
                try? await Task.sleep(for: .milliseconds(wait))
                if let loaded = await Thumbnails.shared.load(url, pixels) {
                    withAnimation(.easeOut(duration: 0.18)) { image = loaded }
                    return
                }
            }
        }
    }
}

/// A page's picture as a sheet: the top of it, cropped to a steady shape.
struct SheetThumb: View {
    let url: URL
    var size = CGSize(width: 132, height: 86)
    var tilt: Double = 0

    var body: some View {
        Picture(url: url, pixels: Int(max(size.width, size.height) * 2.4)) { image in
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fill)
                .frame(width: size.width, height: size.height, alignment: .top)
                .sheet(radius: size.width > 90 ? 8 : 5, edge: size.width > 90 ? 2.5 : 2, lift: size.width > 90 ? 0.8 : 0.5)
        }
        .frame(width: size.width, height: size.height)
        .rotationEffect(.degrees(tilt))
    }
}

/// A few lines of Markdown as text: emphasis shown, tags coloured, found words marked.
struct NoteText: View {
    let text: String
    var found: [String] = []
    var size: CGFloat = 14.5
    var lines: Int?

    var body: some View {
        Text(styled).font(.system(size: size)).lineSpacing(3).foregroundStyle(Ink.primary).lineLimit(lines).frame(maxWidth: .infinity, alignment: .leading)
    }

    private var styled: AttributedString {
        // Code blocks as they were typed, in their own face; the rest as Markdown.
        var out = AttributedString()
        var prose: [Substring] = [], code: [Substring]?
        func flushProse() {
            guard !prose.isEmpty else { return }
            if !out.characters.isEmpty { out += AttributedString("\n") }
            out += markdown(prose.joined(separator: "\n"))
            prose = []
        }
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                if let block = code {
                    flushProse()
                    if !out.characters.isEmpty { out += AttributedString("\n") }
                    out += codeBlock(block.joined(separator: "\n"))
                    code = nil
                } else {
                    code = []
                }
            } else if code != nil {
                code?.append(line)
            } else {
                prose.append(line)
            }
        }
        if let code { prose.append("```"); prose += code }
        flushProse()
        Self.mark(&out, found)
        return out
    }

    private func codeBlock(_ code: String) -> AttributedString {
        var block = AttributedString(code)
        block.font = .custom("GoogleSansCode-Regular", size: size - 1.5)
        block.backgroundColor = Ink.hover
        return block
    }

    private func markdown(_ text: String) -> AttributedString {
        // Headings and lists keep their words; the markers go.
        let tidy = text.split(separator: "\n", omittingEmptySubsequences: false).map { line -> String in
            var line = String(line)
            line = line.replacingOccurrences(of: #"^\s*#{1,6}\s+(.*)$"#, with: "**$1**", options: .regularExpression)
            line = line.replacingOccurrences(of: #"^(\s*)[-*+]\s+\[ \]\s+"#, with: "$1○ ", options: .regularExpression)
            line = line.replacingOccurrences(of: #"^(\s*)[-*+]\s+\[[xX]\]\s+"#, with: "$1● ", options: .regularExpression)
            line = line.replacingOccurrences(of: #"^(\s*)[-*+]\s+"#, with: "$1• ", options: .regularExpression)
            return line
        }.joined(separator: "\n").trimmingCharacters(in: .newlines)
        var out = (try? AttributedString(markdown: tidy, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(tidy)
        let plain = String(out.characters)
        for range in Tags.ranges(in: plain) {
            if let r = Range(range, in: plain), let a = Range(r, in: out) { out[a].foregroundColor = Ink.accent }
        }
        for run in out.runs where run.inlinePresentationIntent?.contains(.code) == true {
            out[run.range].font = .custom("GoogleSansCode-Regular", size: size - 1.5)
        }
        return out
    }

    static func mark(_ text: inout AttributedString, _ words: [String]) {
        let plain = String(text.characters)
        for word in words where word.count > 1 {
            var from = plain.startIndex
            while let r = plain.range(of: word, options: [.caseInsensitive, .diacriticInsensitive], range: from..<plain.endIndex) {
                if let a = Range(r, in: text) { text[a].backgroundColor = Found.color }
                from = r.upperBound
            }
        }
    }
}

enum Found {
    static let color = Color(nsColor: .adaptive(
        light: .rgb(1.0, 0.93, 0.62),
        dark: .rgb(0.85, 0.65, 0.15, 0.36)
    ))
}

/// Where a search found its words, when that wasn't in the note itself.
struct SnippetText: View {
    let hit: Hit

    var body: some View {
        if let snippet = hit.snippet, let label {
            (Text(label + "  ").foregroundStyle(Ink.faint) + Text(styled(snippet)).foregroundStyle(Ink.secondary))
                .font(.system(size: 12.5))
                .lineSpacing(2)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var label: String? {
        switch hit.field {
        case .page: return "on the page"
        case .screen: return "on screen"
        case .picture: return "in a picture"
        case .title: return "in the title"
        case .place, .note, .quote, nil: return nil
        }
    }

    private func styled(_ snippet: Snippet) -> AttributedString {
        snippet.runs.reduce(into: AttributedString()) { out, run in
            var part = AttributedString(run.text)
            if run.matched { part.backgroundColor = Found.color; part.foregroundColor = Ink.primary }
            out += part
        }
    }
}

struct TagChip: View {
    let tag: String
    var selected = false
    var count: Int?
    var action: (() -> Void)?
    @State private var hovering = false

    var body: some View {
        Button { action?() } label: {
            HStack(spacing: 4) {
                Text("#\(tag)")
                if let count { Text("\(count)").foregroundStyle(selected ? .white.opacity(0.7) : Ink.faint).monospacedDigit() }
            }
            .font(.system(size: 11.5, weight: .medium))
            .foregroundStyle(selected ? Color.white : Ink.secondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Capsule().fill(selected ? Ink.well : (hovering && action != nil ? Ink.fillStrong : Ink.fill)))
            .contentShape(Capsule())
        }
        .buttonStyle(Press())
        .disabled(action == nil)
        .onHover { hovering = $0 }
    }
}

/// Tiro, and a line, where there would be notes.
struct Nothing: View {
    let title: String
    let line: String
    var keys: [String] = []
    var mood: DropView.Mood = .awake

    var body: some View {
        VStack(spacing: 0) {
            WatchingDrop(size: 64, mood: mood)
            Text(title).font(.system(size: 16, weight: .semibold)).tracking(-0.2).foregroundStyle(Ink.primary).padding(.top, 18)
            if !line.isEmpty {
                Text(line).font(.system(size: 13)).lineSpacing(2).multilineTextAlignment(.center).foregroundStyle(Ink.secondary).padding(.top, 5).frame(maxWidth: 320)
            }
            if !keys.isEmpty { KeyChips(keys: keys).padding(.top, 16) }
        }
        .padding(.bottom, 60)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
