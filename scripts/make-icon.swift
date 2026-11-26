import AppKit

// Draws the app icon (or, with --mark-only, just the mark) from DropMark.
func render(_ path: String, markOnly: Bool) {
    let S: CGFloat = 1024
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(data: nil, width: Int(S), height: Int(S), bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.translateBy(x: 0, y: S); ctx.scaleBy(x: 1, y: -1)
    func c(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(colorSpace: space, components: [r, g, b, a])! }
    func gradient(_ colors: [CGColor], _ at: [CGFloat] = [0, 1]) -> CGGradient { CGGradient(colorsSpace: space, colors: colors as CFArray, locations: at)! }

    if !markOnly {
        let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
        let shape = CGPath(roundedRect: tile, cornerWidth: 185, cornerHeight: 185, transform: nil)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 10), blur: 28, color: c(0, 0, 0, 0.16))
        ctx.addPath(shape); ctx.setFillColor(c(0.97, 0.97, 0.975)); ctx.fillPath()
        ctx.restoreGState()
        ctx.saveGState(); ctx.addPath(shape); ctx.clip()
        ctx.drawLinearGradient(gradient([c(1, 1, 1), c(0.925, 0.935, 0.955)]), start: CGPoint(x: 0, y: 100), end: CGPoint(x: 0, y: 924), options: [])
        // paper: two lines written, and the one being written ends in the drop
        for (i, width) in [430.0, 330.0].enumerated() {
            let line = CGRect(x: 232, y: 640 + Double(i) * 92, width: width, height: 34)
            ctx.addPath(CGPath(roundedRect: line, cornerWidth: 17, cornerHeight: 17, transform: nil))
        }
        ctx.setFillColor(c(0.17, 0.21, 0.31, 0.10)); ctx.fillPath()
        ctx.restoreGState()
        ctx.saveGState(); ctx.addPath(shape); ctx.setStrokeColor(c(1, 1, 1, 0.9)); ctx.setLineWidth(3); ctx.strokePath(); ctx.restoreGState()
    }

    let box = markOnly ? CGRect(x: 80, y: 70, width: 864, height: 864) : CGRect(x: 318, y: 196, width: 420, height: 440)
    let t = DropMark.transform(fitting: box)
    let body = DropMark.path(DropMark.body(), fitting: box), r = t.a
    let center = CGPoint.zero.applying(t)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: r * 0.12), blur: r * 0.28, color: c(0.11, 0.15, 0.23, 0.32))
    ctx.addPath(body); ctx.setFillColor(c(0.15, 0.18, 0.26)); ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState(); ctx.addPath(body); ctx.clip()
    let b = body.boundingBoxOfPath
    ctx.drawLinearGradient(gradient([c(0.32, 0.38, 0.51), c(0.13, 0.16, 0.23)]), start: CGPoint(x: b.minX, y: b.minY), end: CGPoint(x: b.maxX, y: b.maxY), options: [])
    // the bloom on its shoulder
    ctx.saveGState()
    ctx.translateBy(x: center.x - r * 0.46, y: center.y - r * 0.50); ctx.rotate(by: -0.73); ctx.scaleBy(x: 1, y: 0.55)
    ctx.drawRadialGradient(gradient([c(1, 1, 1, 0.42), c(1, 1, 1, 0)]), startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: r * 0.46, options: [])
    ctx.restoreGState()
    ctx.addPath(body); ctx.setStrokeColor(c(1, 1, 1, 0.22)); ctx.setLineWidth(r * 0.035); ctx.strokePath()
    ctx.restoreGState()
    ctx.addPath(DropMark.path(DropMark.eyes(), fitting: box)); ctx.setFillColor(c(1, 1, 1)); ctx.fillPath()

    try! NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}
render(CommandLine.arguments[1], markOnly: CommandLine.arguments.contains("--mark-only"))
