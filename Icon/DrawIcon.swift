// ShiftControl • native vector app icon, drawn in 1024-unit Cartesian space.
import Foundation
import CoreGraphics
import ImageIO

private let rgb = CGColorSpace(name: CGColorSpace.sRGB)!
private func color(_ hex: Int, _ opacity: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: rgb, components: [
        CGFloat((hex >> 16) & 255) / 255, CGFloat((hex >> 8) & 255) / 255,
        CGFloat(hex & 255) / 255, opacity
    ])!
}

private func squircle(_ inset: CGFloat) -> CGPath {
    let path = CGMutablePath()
    let side = 1024 - 2 * inset
    let x = 512 - inset
    let y = x - side * 0.348
    // Each corner blends continuously into both straight edges.
    for i in 0..<4 {
        let t = CGAffineTransform(translationX: 512, y: 512)
            .rotated(by: -.pi * CGFloat(i) / 2)
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: x, y: y).applying(t)
        }
        if i == 0 { path.move(to: p(-y, x)) }
        path.addLine(to: p(y, x))
        func corner(_ u: CGFloat, _ v: CGFloat) -> CGPoint { p(x - u * side, x - v * side) }
        path.addCurve(to: corner(0.093, 0.036), control1: corner(0.2175, 0),
                      control2: corner(0.151, 0))
        path.addCurve(to: corner(0.036, 0.093), control1: corner(0.0695, 0.0505),
                      control2: corner(0.0505, 0.0695))
        path.addCurve(to: p(x, y), control1: corner(0, 0.151),
                      control2: corner(0, 0.2175))
    }
    path.closeSubpath()
    return path
}

private func draw(_ c: CGContext, size: Int) {
    let pixel = CGFloat(size) / 1024
    let compact = size <= 32
    c.scaleBy(x: pixel, y: pixel)
    c.setAllowsAntialiasing(true)
    c.setShouldAntialias(true)
    func fill(_ shape: CGPath, _ paint: CGColor) {
        c.addPath(shape)
        c.setFillColor(paint)
        c.fillPath()
    }
    func shadow(_ offset: CGFloat, _ blur: CGFloat, _ shade: CGColor) {
        c.setShadow(offset: CGSize(width: 0, height: offset * pixel),
                    blur: blur * pixel, color: shade)
    }
    func gradient(_ shape: CGPath, _ colors: [CGColor],
                  start: CGPoint? = nil, end: CGPoint? = nil) {
        let bounds = shape.boundingBoxOfPath
        let paint = CGGradient(colorsSpace: rgb, colors: colors as CFArray, locations: nil)!
        c.saveGState()
        c.addPath(shape)
        c.clip()
        c.drawLinearGradient(paint,
            start: start ?? CGPoint(x: bounds.midX, y: bounds.maxY),
            end: end ?? CGPoint(x: bounds.midX, y: bounds.minY),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        c.restoreGState()
    }
    let base = squircle(100)
    c.saveGState()
    shadow(-14, 23, color(0x000000, 0.44))
    fill(base, color(0x0C1015))
    c.restoreGState()
    gradient(base, [color(0x717984), color(0x333C46), color(0x12161B), color(0x0A0B0E)])
    gradient(squircle(107), [color(0x3B434E), color(0x232A32), color(0x14191F)])
    let center = CGPoint(x: 512, y: 475)
    func circle(_ radius: CGFloat) -> CGPath {
        CGPath(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius,
                                 width: 2 * radius, height: 2 * radius), transform: nil)
    }
    func polar(_ degree: CGFloat, _ radius: CGFloat) -> CGPoint {
        let angle = degree * .pi / 180
        return CGPoint(x: center.x + cos(angle) * radius, y: center.y + sin(angle) * radius)
    }
    func arc(_ from: CGFloat, _ to: CGFloat, radius: CGFloat, width: CGFloat) -> CGPath {
        let path = CGMutablePath()
        path.addArc(center: center, radius: radius, startAngle: from * .pi / 180,
                    endAngle: to * .pi / 180, clockwise: true)
        return path.copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 2)
    }
    let angle: CGFloat = 42
    let radius: CGFloat = compact ? 284 : 286
    let width: CGFloat = compact ? 76 : 58
    let dial = arc(222, -42, radius: radius, width: width)
    let graduated = arc(222, angle, radius: radius, width: width)
    c.saveGState()
    shadow(-6, 9, color(0x020405, 0.65))
    fill(dial, color(0x4F5962))
    c.restoreGState()
    gradient(dial, [color(0x67727C), color(0x46525E)])
    c.saveGState()
    shadow(0, 25, color(0x29FFC7, 0.22))
    fill(graduated, color(0x63E4C0))
    c.restoreGState()
    gradient(graduated, [color(0x24B79F), color(0x63E4C0), color(0xB6FFDE)],
             start: CGPoint(x: 226, y: 272), end: CGPoint(x: 692, y: 770))
    // Index marks on the inside of the bezel.
    if !compact {
        for i in 0...12 {
            let a = 222 - 22 * CGFloat(i)
            if abs(a - angle) < 12 { continue }
            let major = i.isMultiple(of: 3)
            let path = CGMutablePath()
            path.move(to: polar(a, 217))
            path.addLine(to: polar(a, major ? 177 : 198))
            let paint = (a > angle) ? color(0x91EED6, major ? 0.94 : 0.68)
                                    : color(0xA1B2C0, major ? 0.83 : 0.60)
            fill(path.copy(strokingWithWidth: major ? 15 : 10,
                           lineCap: .round, lineJoin: .round, miterLimit: 2), paint)
        }
    }
    // A counterweighted polished pointer with a light-catching top edge.
    let t = CGAffineTransform(translationX: center.x, y: center.y).rotated(by: angle * .pi / 180)
    func tip(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y).applying(t) }
    let needle = CGMutablePath()
    let half: CGFloat = compact ? 79 : 60
    let cap: CGFloat = compact ? 19 : 10
    needle.move(to: tip(-85, -half + 15))
    needle.addCurve(to: tip(-85, half - 15), control1: tip(-125, -half + 20),
                    control2: tip(-125, half - 20))
    needle.addLine(to: tip(0, half))
    needle.addLine(to: tip(278, cap))
    needle.addQuadCurve(to: tip(278, -cap), control: tip(300, 0))
    needle.addLine(to: tip(0, -half))
    needle.closeSubpath()
    c.saveGState()
    shadow(-12, 14, color(0x05090B, 0.60))
    fill(needle, color(0xF9FAF3))
    c.restoreGState()
    gradient(needle, [color(0xFFFFFF), color(0xFDFFF6), color(0xBECED1)],
             start: tip(0, half), end: tip(0, -half))
    gradient(circle(half + 8), [color(0xFFFFFF), color(0xDCE7E5)])
    gradient(circle(half * 0.54), [color(0x192127), color(0x445159)])
}

private func png(size: Int) throws -> Data {
    let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
                        bytesPerRow: size * 4, space: rgb,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    draw(ctx, size: size)
    let bytes = NSMutableData()
    let writer = CGImageDestinationCreateWithData(bytes, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(writer, ctx.makeImage()!, nil)
    guard CGImageDestinationFinalize(writer) else { throw CocoaError(.fileWriteUnknown) }
    return bytes as Data
}

let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let label = "icon_\(base)x\(base)" + (scale == 2 ? "@2x" : "") + ".png"
        try png(size: base * scale).write(to: output.appendingPathComponent(label))
    }
}
