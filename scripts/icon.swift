// Draws the app icon: a screen at dusk, the island hanging from its top edge, and a wink.
//   swift scripts/icon.swift assets/AppIcon.png
import AppKit

let side = 1024.0, tile = CGRect(x: 100, y: 100, width: 824, height: 824)
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let c = CGContext(data: nil, width: Int(side), height: Int(side), bitsPerComponent: 8, bytesPerRow: 0, space: space,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
func rgb(_ hex: Int, _ a: Double = 1) -> CGColor {
    CGColor(colorSpace: space, components: [Double(hex >> 16 & 255) / 255, Double(hex >> 8 & 255) / 255, Double(hex & 255) / 255, a])!
}
func gradient(_ stops: [(Double, CGColor)]) -> CGGradient {
    CGGradient(colorsSpace: space, colors: stops.map(\.1) as CFArray, locations: stops.map { CGFloat($0.0) })!
}
func glow(_ x: Double, _ y: Double, _ r: Double, _ color: Int, _ a: Double) {
    c.drawRadialGradient(gradient([(0, rgb(color, a)), (1, rgb(color, 0))]), startCenter: CGPoint(x: x, y: y), startRadius: 0,
                         endCenter: CGPoint(x: x, y: y), endRadius: r, options: [])
}
let shape = NSBezierPath(roundedRect: tile, xRadius: 186, yRadius: 186).cgPath

// The tile, with Apple's soft shadow under it.
c.saveGState()
c.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: rgb(0x000000, 0.35))
c.addPath(shape); c.setFillColor(rgb(0x2B2A6B)); c.fillPath()
c.restoreGState()

c.addPath(shape); c.clip()
c.drawLinearGradient(gradient([(0, rgb(0xFFB26B)), (0.3, rgb(0xF26D6D)), (0.62, rgb(0x7B4BC4)), (1, rgb(0x232A72))]),
                     start: CGPoint(x: 512, y: tile.minY), end: CGPoint(x: 512, y: tile.maxY), options: [])
glow(512, 60, 520, 0xFFD9A0, 0.75)
glow(180, 760, 420, 0x3E7BFF, 0.35)
glow(870, 640, 380, 0xD65BD0, 0.35)

// The island: flat against the top, round at the bottom, flaring where it meets the edge.
let left = 276.0, right = 748.0, top = tile.maxY + 2, bottom = 488.0, r = 140.0, flare = 34.0
let island = CGMutablePath()
island.move(to: CGPoint(x: left - flare, y: top))
island.addQuadCurve(to: CGPoint(x: left, y: top - flare), control: CGPoint(x: left, y: top))
island.addLine(to: CGPoint(x: left, y: bottom + r))
island.addCurve(to: CGPoint(x: left + r, y: bottom), control1: CGPoint(x: left, y: bottom + r * 0.4), control2: CGPoint(x: left + r * 0.4, y: bottom))
island.addLine(to: CGPoint(x: right - r, y: bottom))
island.addCurve(to: CGPoint(x: right, y: bottom + r), control1: CGPoint(x: right - r * 0.4, y: bottom), control2: CGPoint(x: right, y: bottom + r * 0.4))
island.addLine(to: CGPoint(x: right, y: top - flare))
island.addQuadCurve(to: CGPoint(x: right + flare, y: top), control: CGPoint(x: right, y: top))
island.closeSubpath()
c.saveGState()
c.setShadow(offset: CGSize(width: 0, height: -18), blur: 60, color: rgb(0x1A0B3A, 0.6))
c.addPath(island); c.setFillColor(rgb(0x000000)); c.fillPath()
c.restoreGState()

// One eye open, looking your way.
let eye = CGRect(x: 346, y: 566, width: 134, height: 160)
c.addPath(CGPath(roundedRect: eye, cornerWidth: 67, cornerHeight: 67, transform: nil)); c.setFillColor(rgb(0xFFFFFF)); c.fillPath()
c.setFillColor(rgb(0x000000)); c.fillEllipse(in: CGRect(x: 390, y: 580, width: 76, height: 76))
c.setFillColor(rgb(0xFFFFFF)); c.fillEllipse(in: CGRect(x: 432, y: 620, width: 24, height: 24))

// And one shut.
let wink = CGMutablePath()
wink.move(to: CGPoint(x: 556, y: 626))
wink.addQuadCurve(to: CGPoint(x: 684, y: 626), control: CGPoint(x: 620, y: 706))
c.addPath(wink); c.setStrokeColor(rgb(0xFFFFFF)); c.setLineWidth(31); c.setLineCap(.round); c.strokePath()

// A thin light along the tile's edge.
c.addPath(NSBezierPath(roundedRect: tile.insetBy(dx: 2, dy: 2), xRadius: 184, yRadius: 184).cgPath)
c.setStrokeColor(rgb(0xFFFFFF, 0.16)); c.setLineWidth(4); c.strokePath()

try! NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!
    .write(to: URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.png"))
