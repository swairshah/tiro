import AppKit
import SwiftUI

// Tiro looks like Fairy Cursor's sibling on purpose. The tokens, the glass card and the layered
// shadow started from its FairyKit (MIT, © 2026 Rima Cao; see LICENSE).

extension NSColor {
    static func adaptive(light: NSColor, dark: NSColor) -> NSColor {
        NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
        }
    }

    static func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: r, green: g, blue: b, alpha: a)
    }
}

private func dynamic(_ light: NSColor, _ dark: NSColor) -> Color {
    Color(nsColor: .adaptive(light: light, dark: dark))
}

/// Glass things that float over other apps: cool slate neutrals, hairlines, a translucent plate.
enum Theme {
    static let slateNS = NSColor.adaptive(
        light: .rgb(28 / 255, 38 / 255, 58 / 255),
        dark: .rgb(220 / 255, 226 / 255, 238 / 255)
    )
    static let textNS = NSColor.adaptive(
        light: .rgb(0x2a / 255, 0x33 / 255, 0x46 / 255),
        dark: .rgb(0xf0 / 255, 0xf2 / 255, 0xf7 / 255)
    )
    static let mutedNS = NSColor.adaptive(
        light: .rgb(0x5a / 255, 0x64 / 255, 0x78 / 255),
        dark: .rgb(0xa2 / 255, 0xaa / 255, 0xb8 / 255)
    )

    static let slate = Color(nsColor: slateNS)
    static let text = Color(nsColor: textNS)
    static let muted = Color(nsColor: mutedNS)
    static let hairline = dynamic(.rgb(28 / 255, 38 / 255, 58 / 255, 0.08), .rgb(1, 1, 1, 0.10))
    static let hairlineStrong = dynamic(.rgb(28 / 255, 38 / 255, 58 / 255, 0.14), .rgb(1, 1, 1, 0.16))
    static let glassFill = dynamic(.rgb(1, 1, 1, 0.72), .rgb(0x1e / 255, 0x20 / 255, 0x26 / 255, 0.80))
    static let glassTint = dynamic(.rgb(1, 1, 1, 0.28), .rgb(0, 0, 0, 0.28))
    static let pillFill = dynamic(.rgb(1, 1, 1, 0.86), .rgb(0x22 / 255, 0x24 / 255, 0x2a / 255, 0.88))

    /// Barlow, bundled from resources/fonts and registered at launch.
    static func font(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        switch weight {
        case .semibold, .bold, .heavy, .black: return .custom("Barlow-SemiBold", size: size)
        case .medium: return .custom("Barlow-Medium", size: size)
        default: return .custom("Barlow-Regular", size: size)
        }
    }

    /// A lit top edge.
    static let rim = LinearGradient(colors: [.white.opacity(0.78), .white.opacity(0.18), .white.opacity(0)], startPoint: .top, endPoint: .bottom)
}

/// Paper things (the library, Settings, the guide): light paper in Aqua, charcoal in Dark Mode.
enum Ink {
    static let pageNS = NSColor.adaptive(light: .rgb(1, 1, 1), dark: .rgb(0x18 / 255, 0x19 / 255, 0x1d / 255))
    static let wellNS = NSColor.adaptive(light: .rgb(0.17, 0.21, 0.31), dark: .rgb(0.45, 0.56, 0.78))
    static let accentNS = NSColor.adaptive(light: .rgb(0.243, 0.539, 0.877), dark: .rgb(0.36, 0.65, 0.98))

    static let page = Color(nsColor: pageNS)
    static let card = dynamic(.rgb(1, 1, 1), .rgb(0x20 / 255, 0x22 / 255, 0x27 / 255))
    static let primary = dynamic(.rgb(0x1d / 255, 0x1d / 255, 0x1f / 255), .rgb(0xf2 / 255, 0xf2 / 255, 0xf5 / 255))
    static let secondary = dynamic(.rgb(0x6e / 255, 0x6e / 255, 0x73 / 255), .rgb(0xa4 / 255, 0xa6 / 255, 0xae / 255))
    static let faint = dynamic(.rgb(0xa1 / 255, 0xa1 / 255, 0xa6 / 255), .rgb(0x70 / 255, 0x73 / 255, 0x7d / 255))
    static let fill = dynamic(.rgb(0xf2 / 255, 0xf2 / 255, 0xf5 / 255), .rgb(0x2a / 255, 0x2c / 255, 0x33 / 255))
    static let fillStrong = dynamic(.rgb(0xe3 / 255, 0xe3 / 255, 0xe8 / 255), .rgb(0x37 / 255, 0x3a / 255, 0x44 / 255))
    /// Under the pointer.
    static let hover = dynamic(.rgb(0xf7 / 255, 0xf7 / 255, 0xf9 / 255), .rgb(0x22 / 255, 0x24 / 255, 0x2a / 255))
    /// Empty calendar cells and subtle inset wells.
    static let subtle = dynamic(.rgb(0xfa / 255, 0xfa / 255, 0xfb / 255), .rgb(0x1c / 255, 0x1d / 255, 0x22 / 255))
    /// The sidebar: paper, a breath off the main canvas.
    static let margin = dynamic(.rgb(0xfa / 255, 0xfa / 255, 0xfb / 255), .rgb(0x14 / 255, 0x15 / 255, 0x18 / 255))
    static let border = dynamic(.rgb(0, 0, 0, 0.08), .rgb(1, 1, 1, 0.11))
    /// Text on top of `Ink.primary` (white in light mode, dark in dark mode).
    static let buttonText = dynamic(.rgb(1, 1, 1), .rgb(0x18 / 255, 0x19 / 255, 0x1d / 255))
    static let accent = Color(nsColor: accentNS)
    /// Tiro's own blue-black, and the wash of it that shades the calendar.
    static let well = Color(nsColor: wellNS)

    static func wash(_ level: Int) -> Color { well.opacity([0, 0.12, 0.26, 0.56, 0.84][min(4, max(0, level))]) }
}

/// Crisp contact edge, mid key shadow, wide ambient one, with the card's own shape cut out so it
/// never greys translucent glass from behind. `lift` scales the spread.
struct CardShadow<S: Shape>: View {
    let shape: S
    var lift: CGFloat = 1
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let base = scheme == .dark ? Color.black : Color(red: 28 / 255, green: 38 / 255, blue: 58 / 255)
        let boost: Double = scheme == .dark ? 2.4 : 1
        ZStack {
            layer(base, min(0.6, 0.10 * boost), blur: 0.8, y: 0.6)
            layer(base, min(0.5, 0.07 * boost), blur: 5 * lift, y: 3 * lift)
            layer(base, min(0.45, 0.06 * boost), blur: 16 * lift, y: 12 * lift)
        }
        .mask {
            Rectangle().padding(-80).overlay(shape.blendMode(.destinationOut)).compositingGroup()
        }
        .allowsHitTesting(false)
    }

    private func layer(_ color: Color, _ opacity: Double, blur: CGFloat, y: CGFloat) -> some View {
        shape.fill(color.opacity(opacity)).blur(radius: blur).offset(y: y)
    }
}

/// The card Settings, the guide and an open note are drawn on.
struct PaperCard<S: InsettableShape>: View {
    let shape: S
    var lift: CGFloat = 1.3

    var body: some View {
        shape
            .fill(Ink.card)
            .overlay(shape.strokeBorder(Ink.border, lineWidth: 0.5))
            .background(CardShadow(shape: shape, lift: lift))
    }
}

extension View {
    /// A picture of a screen as a sheet of paper: crisp edge, soft shadow.
    func sheet(radius: CGFloat = 8, edge: CGFloat = 2.5, lift: CGFloat = 1) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return clipShape(shape)
            .overlay(shape.inset(by: -edge / 2).stroke(Ink.card, lineWidth: edge))
            .overlay(shape.inset(by: -edge).stroke(Ink.border, lineWidth: 0.5))
            .shadow(color: .black.opacity(0.18 * lift), radius: 9 * lift, x: 0, y: 6 * lift)
            .shadow(color: .black.opacity(0.09), radius: 2, x: 0, y: 1)
    }
}
