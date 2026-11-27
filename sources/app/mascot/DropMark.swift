import CoreGraphics

/// Tiro's marks:
/// - `DropMark`: a slim, bright little vintage pencil leaning down-left (used by the cursor,
///   in the composer, at the screen edge, and in the sidebar).
/// - `StenoMenuMark`: a characterful spiral-bound steno pad with wire loops, curled corner,
///   and knocked-out shorthand squiggles (used in the menu bar and as Tiro's flat glyph).
enum DropMark {
    /// Rotation so the tip points down-left.
    static let lean: CGFloat = 38 * .pi / 180

    static let halfWidth: CGFloat = 0.255
    static let eraserTop: CGFloat = -1.00
    static let eraserBottom: CGFloat = -0.72
    static let ferruleBottom: CGFloat = -0.55
    static let barrelBottom: CGFloat = 0.44
    static let woodBottom: CGFloat = 0.82
    static let tipBottom: CGFloat = 1.04

    /// Bounding box of the rotated pencil silhouette.
    static let bounds: CGRect = body().boundingBoxOfPath

    private static var rotation: CGAffineTransform { CGAffineTransform(rotationAngle: lean) }

    private static func rotated(_ path: CGPath) -> CGPath {
        var t = rotation
        return path.copy(using: &t) ?? path
    }

    /// Full outer silhouette of the small pencil.
    static func body() -> CGPath {
        let w = halfWidth
        let r: CGFloat = 0.12
        let p = CGMutablePath()
        p.move(to: CGPoint(x: -w, y: eraserTop + r))
        p.addQuadCurve(to: CGPoint(x: -w + r, y: eraserTop), control: CGPoint(x: -w, y: eraserTop))
        p.addLine(to: CGPoint(x: w - r, y: eraserTop))
        p.addQuadCurve(to: CGPoint(x: w, y: eraserTop + r), control: CGPoint(x: w, y: eraserTop))
        p.addLine(to: CGPoint(x: w, y: barrelBottom))
        p.addLine(to: CGPoint(x: 0.04, y: tipBottom - 0.035))
        p.addQuadCurve(to: CGPoint(x: -0.04, y: tipBottom - 0.035), control: CGPoint(x: 0, y: tipBottom + 0.03))
        p.addLine(to: CGPoint(x: -w, y: barrelBottom))
        p.closeSubpath()
        return rotated(p)
    }

    static func eraser() -> CGPath {
        let w = halfWidth
        let r: CGFloat = 0.12
        let p = CGMutablePath()
        p.move(to: CGPoint(x: -w, y: eraserTop + r))
        p.addQuadCurve(to: CGPoint(x: -w + r, y: eraserTop), control: CGPoint(x: -w, y: eraserTop))
        p.addLine(to: CGPoint(x: w - r, y: eraserTop))
        p.addQuadCurve(to: CGPoint(x: w, y: eraserTop + r), control: CGPoint(x: w, y: eraserTop))
        p.addLine(to: CGPoint(x: w, y: eraserBottom))
        p.addLine(to: CGPoint(x: -w, y: eraserBottom))
        p.closeSubpath()
        return rotated(p)
    }

    static func ferrule() -> CGPath {
        let w = halfWidth
        return rotated(CGPath(rect: CGRect(x: -w, y: eraserBottom, width: w * 2, height: ferruleBottom - eraserBottom), transform: nil))
    }

    static func barrel() -> CGPath {
        let w = halfWidth
        return rotated(CGPath(rect: CGRect(x: -w, y: ferruleBottom, width: w * 2, height: barrelBottom - ferruleBottom), transform: nil))
    }

    /// Bright highlight facet along the left third of the barrel.
    static func barrelHighlight() -> CGPath {
        let w = halfWidth
        return rotated(CGPath(rect: CGRect(x: -w, y: ferruleBottom, width: w * 0.62, height: barrelBottom - ferruleBottom), transform: nil))
    }

    /// Warm shaded facet along the right third of the barrel.
    static func barrelShade() -> CGPath {
        let w = halfWidth
        return rotated(CGPath(rect: CGRect(x: w * 0.34, y: ferruleBottom, width: w * 0.66, height: barrelBottom - ferruleBottom), transform: nil))
    }

    static func woodCone() -> CGPath {
        let w = halfWidth
        let tipW: CGFloat = 0.105
        let p = CGMutablePath()
        p.move(to: CGPoint(x: -w, y: barrelBottom))
        p.addLine(to: CGPoint(x: w, y: barrelBottom))
        p.addLine(to: CGPoint(x: tipW, y: woodBottom))
        p.addLine(to: CGPoint(x: -tipW, y: woodBottom))
        p.closeSubpath()
        return rotated(p)
    }

    static func graphite() -> CGPath {
        let tipW: CGFloat = 0.105
        let p = CGMutablePath()
        p.move(to: CGPoint(x: -tipW, y: woodBottom))
        p.addLine(to: CGPoint(x: tipW, y: woodBottom))
        p.addLine(to: CGPoint(x: 0.04, y: tipBottom - 0.035))
        p.addQuadCurve(to: CGPoint(x: -0.04, y: tipBottom - 0.035), control: CGPoint(x: 0, y: tipBottom + 0.03))
        p.closeSubpath()
        return rotated(p)
    }

    static func detailLines() -> CGPath {
        let w = halfWidth
        let p = CGMutablePath()
        p.move(to: CGPoint(x: -w, y: eraserBottom))
        p.addLine(to: CGPoint(x: w, y: eraserBottom))
        p.move(to: CGPoint(x: -w, y: ferruleBottom))
        p.addLine(to: CGPoint(x: w, y: ferruleBottom))
        p.move(to: CGPoint(x: -w, y: barrelBottom))
        p.addLine(to: CGPoint(x: w, y: barrelBottom))
        return rotated(p)
    }

    static func monochromeCutouts() -> CGPath {
        let w = halfWidth + 0.06
        let p = CGMutablePath()
        p.addRect(CGRect(x: -w, y: eraserBottom + 0.02, width: w * 2, height: (ferruleBottom - eraserBottom) - 0.04))
        p.addRect(CGRect(x: -w, y: barrelBottom - 0.05, width: w * 2, height: 0.10))
        return rotated(p)
    }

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

/// Characterful reporter's steno pad mark for the menu bar (drawn in a 0…20 × 0…20 unit grid, y-down).
enum StenoMenuMark {
    /// Draw the spiral-bound steno pad into `context`, fitting `rect`.
    static func draw(in context: CGContext, rect: CGRect, filled: Bool) {
        let scale = min(rect.width, rect.height) / 20.0
        let ox = rect.midX - 10 * scale
        let oy = rect.midY - 10 * scale

        context.saveGState()
        context.translateBy(x: ox, y: oy)
        context.scaleBy(x: scale, y: scale)
        // Slight jaunty reporter-pad tilt for character
        context.translateBy(x: 10, y: 10.5)
        context.rotate(by: -0.06)
        context.translateBy(x: -10, y: -10.5)

        // Pad body with a curled dog-ear notch at bottom-right
        let pad = CGMutablePath()
        pad.move(to: CGPoint(x: 3.4, y: 4.2))
        pad.addLine(to: CGPoint(x: 16.6, y: 4.2))
        pad.addQuadCurve(to: CGPoint(x: 18.0, y: 5.7), control: CGPoint(x: 18.0, y: 4.2))
        pad.addLine(to: CGPoint(x: 18.0, y: 14.2))
        // Curled bottom-right corner
        pad.addQuadCurve(to: CGPoint(x: 13.6, y: 18.6), control: CGPoint(x: 16.5, y: 17.2))
        pad.addLine(to: CGPoint(x: 3.6, y: 18.6))
        pad.addQuadCurve(to: CGPoint(x: 2.0, y: 17.0), control: CGPoint(x: 2.0, y: 18.6))
        pad.addLine(to: CGPoint(x: 2.0, y: 5.7))
        pad.addQuadCurve(to: CGPoint(x: 3.4, y: 4.2), control: CGPoint(x: 2.0, y: 4.2))
        pad.closeSubpath()

        // Four bold spiral wire rings arching across the top
        let ringXs: [CGFloat] = [5.1, 8.35, 11.65, 14.9]
        let rings = CGMutablePath()
        for rx in ringXs {
            rings.move(to: CGPoint(x: rx - 0.85, y: 4.9))
            rings.addCurve(
                to: CGPoint(x: rx + 0.85, y: 4.9),
                control1: CGPoint(x: rx - 1.15, y: 1.2),
                control2: CGPoint(x: rx + 1.15, y: 1.2)
            )
        }

        // Lively hand-drawn shorthand squiggles
        let squiggle1 = CGMutablePath()
        squiggle1.move(to: CGPoint(x: 4.9, y: 9.7))
        squiggle1.addCurve(to: CGPoint(x: 9.2, y: 9.4), control1: CGPoint(x: 6.3, y: 7.4), control2: CGPoint(x: 7.8, y: 11.6))
        squiggle1.addCurve(to: CGPoint(x: 14.8, y: 9.2), control1: CGPoint(x: 10.8, y: 7.3), control2: CGPoint(x: 12.6, y: 10.7))

        let squiggle2 = CGMutablePath()
        squiggle2.move(to: CGPoint(x: 4.9, y: 13.8))
        squiggle2.addCurve(to: CGPoint(x: 8.6, y: 13.5), control1: CGPoint(x: 6.1, y: 12.0), control2: CGPoint(x: 7.4, y: 15.3))
        squiggle2.addCurve(to: CGPoint(x: 12.1, y: 13.4), control1: CGPoint(x: 9.8, y: 12.0), control2: CGPoint(x: 10.9, y: 14.4))

        context.setLineCap(.round)
        context.setLineJoin(.round)

        if filled {
            // Solid pad silhouette
            context.addPath(pad)
            context.fillPath()

            // Spiral rings on top
            context.addPath(rings)
            context.setLineWidth(1.55)
            context.strokePath()

            // Punch out spiral binder holes, shorthand squiggles, and curled corner fold in clear
            context.setBlendMode(.clear)
            for rx in ringXs {
                context.fillEllipse(in: CGRect(x: rx - 0.85, y: 4.55, width: 1.7, height: 1.7))
            }
            context.addPath(squiggle1)
            context.addPath(squiggle2)
            context.setLineWidth(1.55)
            context.strokePath()

            // Small curled-page crease at bottom-right
            let crease = CGMutablePath()
            crease.move(to: CGPoint(x: 13.6, y: 18.4))
            crease.addQuadCurve(to: CGPoint(x: 14.4, y: 14.7), control: CGPoint(x: 13.5, y: 15.6))
            crease.addQuadCurve(to: CGPoint(x: 17.9, y: 14.2), control: CGPoint(x: 15.8, y: 14.3))
            context.addPath(crease)
            context.setLineWidth(1.25)
            context.strokePath()
        } else {
            // Outline pad (asleep / winking state)
            context.addPath(pad)
            context.setLineWidth(1.5)
            context.strokePath()
            context.addPath(rings)
            context.setLineWidth(1.4)
            context.strokePath()
            context.addPath(squiggle1)
            context.setLineWidth(1.3)
            context.strokePath()
        }

        context.restoreGState()
    }
}
