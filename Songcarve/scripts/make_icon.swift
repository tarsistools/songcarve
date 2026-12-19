import AppKit
import CoreGraphics
import Foundation

// Songcarve app icon — 1920s "Golden Age of Aviation" emblem (1024×1024 PNG).
let size = 1024
let cs = CGColorSpaceCreateDeviceRGB()
guard let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                          space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { fatalError("no context") }

func color(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(red: CGFloat((hex >> 16) & 0xFF) / 255.0, green: CGFloat((hex >> 8) & 0xFF) / 255.0,
            blue: CGFloat(hex & 0xFF) / 255.0, alpha: a)
}

let inset: CGFloat = 82
let rect = CGRect(x: inset, y: inset, width: CGFloat(size) - 2 * inset, height: CGFloat(size) - 2 * inset)
let radius: CGFloat = 190
let squircle = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)

// Soft shadow under the icon tile.
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -18), blur: 36, color: color(0x000000, 0.55))
ctx.addPath(squircle)
ctx.setFillColor(color(0x0C1C2B))
ctx.fillPath()
ctx.restoreGState()

// Navy tile with subtle depth.
ctx.saveGState()
ctx.addPath(squircle)
ctx.clip()
let bg = CGGradient(colorsSpace: cs, colors: [color(0x16324A), color(0x0D2032), color(0x081420), color(0x060E16)] as CFArray, locations: [0, 0.45, 0.8, 1])!
ctx.drawLinearGradient(bg, start: CGPoint(x: rect.minX, y: rect.maxY), end: CGPoint(x: rect.maxX, y: rect.minY), options: [])

// Sunburst rays from the centre (very subtle brass).
let center = CGPoint(x: 512, y: 512)
ctx.saveGState()
ctx.setStrokeColor(color(0xE8C67E, 0.06))
ctx.setLineWidth(4)
let rayCount = 36
for i in 0..<rayCount {
    let angle = Double(i) * 2.0 * .pi / Double(rayCount)
    ctx.move(to: center)
    ctx.addLine(to: CGPoint(x: center.x + CGFloat(cos(angle)) * 760, y: center.y + CGFloat(sin(angle)) * 760))
}
ctx.strokePath()
ctx.restoreGState()

// Soft brass glow behind the emblem.
let glow = CGGradient(colorsSpace: cs, colors: [color(0xE8C67E, 0.20), color(0xE8C67E, 0.0)] as CFArray, locations: [0, 1])!
ctx.drawRadialGradient(glow, startCenter: center, startRadius: 60, endCenter: center, endRadius: 470, options: [])
ctx.restoreGState()

// Double brass Art Deco border.
ctx.saveGState()
ctx.addPath(CGPath(roundedRect: rect.insetBy(dx: 16, dy: 16), cornerWidth: radius - 16, cornerHeight: radius - 16, transform: nil))
ctx.setStrokeColor(color(0xD9B56A, 0.9))
ctx.setLineWidth(7)
ctx.strokePath()
ctx.addPath(CGPath(roundedRect: rect.insetBy(dx: 34, dy: 34), cornerWidth: radius - 34, cornerHeight: radius - 34, transform: nil))
ctx.setStrokeColor(color(0xD9B56A, 0.38))
ctx.setLineWidth(3)
ctx.strokePath()
ctx.restoreGState()

// ---- Winged roundel ----
let brassGrad = CGGradient(colorsSpace: cs, colors: [color(0xF3D492), color(0xD2A75B), color(0x9A7436)] as CFArray, locations: [0, 0.5, 1])!

// Art-deco wings (three stepped feathers each side).
func drawWing(dir: CGFloat) {
    let feathers: [(offsetY: CGFloat, length: CGFloat, thickness: CGFloat, alpha: CGFloat)] = [
        (26, 168, 26, 1.0), (-6, 128, 22, 0.88), (-34, 86, 18, 0.72),
    ]
    for f in feathers {
        let startX = center.x + dir * 246
        let endX = startX + dir * f.length
        let y = center.y + f.offsetY
        let path = CGMutablePath()
        let r = f.thickness / 2
        let x0 = min(startX, endX), x1 = max(startX, endX)
        // tapered feather: rounded rectangle, thinner at the outer tip
        path.move(to: CGPoint(x: x0 + (dir > 0 ? 0 : 0), y: y - r))
        path.addLine(to: CGPoint(x: x1 - (dir > 0 ? 26 : 0), y: y - r * 0.72))
        path.addQuadCurve(to: CGPoint(x: x1 + (dir > 0 ? 8 : -8), y: y), control: CGPoint(x: x1 + (dir > 0 ? 28 : -28), y: y))
        path.addQuadCurve(to: CGPoint(x: x1 - (dir > 0 ? 26 : 0), y: y + r * 0.72), control: CGPoint(x: x1 + (dir > 0 ? 28 : -28), y: y))
        path.addLine(to: CGPoint(x: x0, y: y + r))
        path.closeSubpath()
        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        ctx.setAlpha(f.alpha)
        ctx.drawLinearGradient(brassGrad, start: CGPoint(x: center.x, y: y + r), end: CGPoint(x: center.x + dir * 430, y: y - r), options: [])
        ctx.restoreGState()
    }
}
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 22, color: color(0x000000, 0.5))
drawWing(dir: -1)
drawWing(dir: 1)
ctx.restoreGState()

// Outer brass ring + inner hairline.
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 26, color: color(0x000000, 0.55))
ctx.addEllipse(in: CGRect(x: center.x - 188, y: center.y - 188, width: 376, height: 376))
ctx.setFillColor(color(0x0A1826))
ctx.fillPath()
ctx.restoreGState()

let ringRect = CGRect(x: center.x - 188, y: center.y - 188, width: 376, height: 376)
ctx.saveGState()
ctx.addEllipse(in: ringRect)
ctx.clip()
ctx.drawLinearGradient(brassGrad, start: CGPoint(x: ringRect.minX, y: ringRect.maxY), end: CGPoint(x: ringRect.maxX, y: ringRect.minY), options: [])
ctx.restoreGState()

// Inner burgundy enamel disc.
let discRect = ringRect.insetBy(dx: 26, dy: 26)
ctx.saveGState()
ctx.addEllipse(in: discRect)
ctx.clip()
let enamel = CGGradient(colorsSpace: cs, colors: [color(0x8E2B3A), color(0x5E1A26), color(0x3A0E18)] as CFArray, locations: [0, 0.55, 1])!
ctx.drawRadialGradient(enamel, startCenter: CGPoint(x: center.x - 40, y: center.y + 50), startRadius: 10, endCenter: center, endRadius: 190, options: [])
// subtle highlight arc
ctx.setStrokeColor(color(0xFFFFFF, 0.10))
ctx.setLineWidth(3)
ctx.addArc(center: center, radius: 132, startAngle: .pi * 0.62, endAngle: .pi * 0.98, clockwise: false)
ctx.strokePath()
ctx.restoreGState()

// Enamel hairline ring.
ctx.setStrokeColor(color(0x1A0A10, 0.9))
ctx.setLineWidth(5)
ctx.strokeEllipse(in: discRect)

// Chord-waveform bars inside the roundel (parchment + one brass bar).
let bars: [(height: CGFloat, brass: Bool)] = [(116, false), (182, false), (248, true), (164, false), (104, false)]
let barW: CGFloat = 36
let gap: CGFloat = 14
let total = CGFloat(bars.count) * barW + CGFloat(bars.count - 1) * gap
var bx = center.x - total / 2
for b in bars {
    let r = CGRect(x: bx, y: center.y - b.height / 2, width: barW, height: b.height)
    let path = CGPath(roundedRect: r, cornerWidth: barW / 2, cornerHeight: barW / 2, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -6), blur: 12, color: color(0x1A0A10, 0.55))
    ctx.addPath(path)
    if b.brass {
        ctx.clip()
        ctx.drawLinearGradient(brassGrad, start: CGPoint(x: 0, y: r.maxY), end: CGPoint(x: 0, y: r.minY), options: [])
    } else {
        ctx.setFillColor(color(0xF3E9D6, 0.96))
        ctx.fillPath()
    }
    ctx.restoreGState()
    bx += barW + gap
}

// Small brass diamond at the top of the ring.
ctx.saveGState()
let dSize: CGFloat = 20
let top = CGPoint(x: center.x, y: center.y + 272)
let diamond = CGMutablePath()
diamond.move(to: CGPoint(x: top.x, y: top.y + dSize))
diamond.addLine(to: CGPoint(x: top.x + dSize, y: top.y))
diamond.addLine(to: CGPoint(x: top.x, y: top.y - dSize))
diamond.addLine(to: CGPoint(x: top.x - dSize, y: top.y))
diamond.closeSubpath()
ctx.addPath(diamond)
ctx.setFillColor(color(0xE8C67E))
ctx.fillPath()
ctx.restoreGState()

// Subtle inner rim highlight on the tile.
ctx.saveGState()
ctx.addPath(CGPath(roundedRect: rect.insetBy(dx: 2, dy: 2), cornerWidth: radius, cornerHeight: radius, transform: nil))
ctx.setStrokeColor(color(0xFFFFFF, 0.10))
ctx.setLineWidth(4)
ctx.strokePath()
ctx.restoreGState()

guard let image = ctx.makeImage() else { fatalError("no image") }
let rep = NSBitmapImageRep(cgImage: image)
guard let png = rep.representation(using: .png, properties: [:]) else { fatalError("no png") }
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon_1024.png"
try png.write(to: URL(fileURLWithPath: out))
print("wrote \(out)")
