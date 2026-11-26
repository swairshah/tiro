import SwiftUI

// Tiro looks like Fairy Cursor's sibling on purpose. The tokens, the glass card and the layered
// shadow started from its FairyKit (MIT, © 2026 Rima Cao; see LICENSE).

/// Glass things that float over other apps: cool slate neutrals, hairlines, a white plate.
enum Theme {
    static let slate = Color(red: 28 / 255, green: 38 / 255, blue: 58 / 255)
    static let text = Color(red: 0x2a / 255, green: 0x33 / 255, blue: 0x46 / 255)
    static let muted = Color(red: 0x5a / 255, green: 0x64 / 255, blue: 0x78 / 255)
    static let hairline = slate.opacity(0.08)
    static let hairlineStrong = slate.opacity(0.14)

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

/// Paper things (the library, Settings, the guide): a white page, near-black ink in three
/// strengths, one pale fill, and a blue kept for what is live or found.
enum Ink {
    static let primary = Color(red: 0x1d / 255, green: 0x1d / 255, blue: 0x1f / 255)
    static let secondary = Color(red: 0x6e / 255, green: 0x6e / 255, blue: 0x73 / 255)
    static let faint = Color(red: 0xa1 / 255, green: 0xa1 / 255, blue: 0xa6 / 255)
    static let fill = Color(red: 0xf2 / 255, green: 0xf2 / 255, blue: 0xf5 / 255)
    /// Under the pointer.
    static let hover = Color(red: 0xf7 / 255, green: 0xf7 / 255, blue: 0xf9 / 255)
    /// The sidebar: paper, a breath off white.
    static let margin = Color(red: 0xfa / 255, green: 0xfa / 255, blue: 0xfb / 255)
    static let accent = Color(red: 0.243, green: 0.539, blue: 0.877)
    /// Tiro's own blue-black, and the wash of it that shades the calendar.
    static let well = Color(red: 0.17, green: 0.21, blue: 0.31)

    static func wash(_ level: Int) -> Color { well.opacity([0, 0.10, 0.23, 0.56, 0.84][min(4, max(0, level))]) }
}

/// Crisp contact edge, mid key shadow, wide ambient one, with the card's own shape cut out so it
/// never greys translucent glass from behind. `lift` scales the spread.
struct CardShadow<S: Shape>: View {
    let shape: S
    var lift: CGFloat = 1

    var body: some View {
        ZStack {
            layer(0.10, blur: 0.8, y: 0.6)
            layer(0.07, blur: 5 * lift, y: 3 * lift)
            layer(0.06, blur: 16 * lift, y: 12 * lift)
        }
        .mask {
            Rectangle().padding(-80).overlay(shape.blendMode(.destinationOut)).compositingGroup()
        }
        .allowsHitTesting(false)
    }

    private func layer(_ opacity: Double, blur: CGFloat, y: CGFloat) -> some View {
        shape.fill(Theme.slate.opacity(opacity)).blur(radius: blur).offset(y: y)
    }
}

/// The white card Settings, the guide and an open note are drawn on.
struct PaperCard<S: InsettableShape>: View {
    let shape: S
    var lift: CGFloat = 1.3

    var body: some View {
        shape
            .fill(Color.white)
            .overlay(shape.strokeBorder(Color.black.opacity(0.08), lineWidth: 0.5))
            .background(CardShadow(shape: shape, lift: lift))
    }
}

extension View {
    /// A picture of a screen as a sheet of paper: white edge, soft shadow.
    func sheet(radius: CGFloat = 8, edge: CGFloat = 2.5, lift: CGFloat = 1) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return clipShape(shape)
            .overlay(shape.inset(by: -edge / 2).stroke(Color.white, lineWidth: edge))
            .overlay(shape.inset(by: -edge).stroke(Color.black.opacity(0.09), lineWidth: 0.5))
            .shadow(color: .black.opacity(0.14 * lift), radius: 9 * lift, x: 0, y: 6 * lift)
            .shadow(color: .black.opacity(0.07), radius: 2, x: 0, y: 1)
    }
}
