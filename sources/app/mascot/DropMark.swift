import CoreGraphics

/// Tiro's mark: a drop of ink whose tip leans up and to the left, the way a cursor points, with
/// two eyes. One source for the character on screen, the menu bar glyph and the app icon
/// (`scripts/make-icon.swift` compiles against this file).
///
/// Geometry is in units of the drop's radius around the centre of its round part, y pointing down.
enum DropMark {
    /// How far the tip leans from straight up.
    static let lean: CGFloat = -38 * .pi / 180
    /// What the leaning drop fills: x from -1 to 1, and y from the tip to 1.
    static let bounds = CGRect(x: -1, y: -1.26, width: 2, height: 2.26)

    static func body() -> CGPath {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: -0.10, y: -1.46))
        // a rounded tip, then down one side, around, and up the other
        p.addQuadCurve(to: CGPoint(x: 0.10, y: -1.46), control: CGPoint(x: 0, y: -1.66))
        p.addCurve(to: CGPoint(x: 1, y: 0), control1: CGPoint(x: 0.30, y: -1.02), control2: CGPoint(x: 1, y: -0.66))
        p.addCurve(to: CGPoint(x: 0, y: 1), control1: CGPoint(x: 1, y: 0.552), control2: CGPoint(x: 0.552, y: 1))
        p.addCurve(to: CGPoint(x: -1, y: 0), control1: CGPoint(x: -0.552, y: 1), control2: CGPoint(x: -1, y: 0.552))
        p.addCurve(to: CGPoint(x: -0.10, y: -1.46), control1: CGPoint(x: -1, y: -0.66), control2: CGPoint(x: -0.30, y: -1.02))
        p.closeSubpath()
        var t = CGAffineTransform(rotationAngle: lean)
        return p.copy(using: &t) ?? p
    }

    static let eyeSize = CGSize(width: 0.31, height: 0.56)
    static let eyeCenters = [CGPoint(x: -0.29, y: -0.02), CGPoint(x: 0.37, y: -0.06)]
    static let eyeTilt: CGFloat = -0.10

    static func eyes() -> CGPath {
        let p = CGMutablePath()
        for c in eyeCenters {
            let t = CGAffineTransform(translationX: c.x, y: c.y).rotated(by: eyeTilt)
            p.addEllipse(in: CGRect(x: -eyeSize.width / 2, y: -eyeSize.height / 2, width: eyeSize.width, height: eyeSize.height), transform: t)
        }
        return p
    }

    /// Drop space to `rect`, scaled to fit and centred. `yUp` flips it for bottom-left-origin contexts.
    static func transform(fitting rect: CGRect, yUp: Bool = false) -> CGAffineTransform {
        let scale = min(rect.width / bounds.width, rect.height / bounds.height)
        return CGAffineTransform(translationX: rect.midX, y: rect.midY)
            .scaledBy(x: scale, y: yUp ? -scale : scale)
            .translatedBy(x: -bounds.midX, y: -bounds.midY)
    }

    static func path(_ shape: CGPath, fitting rect: CGRect, yUp: Bool = false) -> CGPath {
        var t = transform(fitting: rect, yUp: yUp)
        return shape.copy(using: &t) ?? shape
    }
}
