// Draws the Y2 Sync app icon with CoreGraphics.
// Usage: swift scripts/make-icon.swift <outfolder> [--readme <png path>]
import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

let space = CGColorSpace(name: CGColorSpace.sRGB)!
func col(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: space, components: [CGFloat((hex >> 16) & 255) / 255, CGFloat((hex >> 8) & 255) / 255, CGFloat(hex & 255) / 255, a])!
}
func grad(_ stops: [(UInt32, CGFloat)]) -> CGGradient {
    CGGradient(colorsSpace: space, colors: stops.map { col($0.0) } as CFArray, locations: stops.map { $0.1 })!
}
func rrect(_ r: CGRect, _ radius: CGFloat) -> CGPath {
    CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil)
}
/// Superellipse approximating Apple's continuous-corner tile.
func squircle(_ r: CGRect, n: CGFloat = 5) -> CGPath {
    let p = CGMutablePath()
    let steps = 360
    for i in 0...steps {
        let t = CGFloat(i) / CGFloat(steps) * 2 * .pi
        let c = cos(t), s = sin(t)
        let x = r.midX + r.width / 2 * (c < 0 ? -1 : 1) * pow(abs(c), 2 / n)
        let y = r.midY + r.height / 2 * (s < 0 ? -1 : 1) * pow(abs(s), 2 / n)
        i == 0 ? p.move(to: CGPoint(x: x, y: y)) : p.addLine(to: CGPoint(x: x, y: y))
    }
    p.closeSubpath()
    return p
}
func fill(_ c: CGContext, _ path: CGPath, _ g: CGGradient, from: CGPoint, to: CGPoint) {
    c.saveGState(); c.addPath(path); c.clip()
    c.drawLinearGradient(g, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    c.restoreGState()
}
func shadowed(_ c: CGContext, dy: CGFloat, blur: CGFloat, alpha: CGFloat, _ body: () -> Void) {
    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: -dy), blur: blur, color: col(0x0A0030, alpha))
    c.beginTransparencyLayer(auxiliaryInfo: nil)
    body()
    c.endTransparencyLayer()
    c.restoreGState()
}

/// Two beamed eighth notes, centered at (cx, cy), about `w` wide.
func note(_ c: CGContext, cx: CGFloat, cy: CGFloat, w: CGFloat) {
    c.saveGState()
    c.translateBy(x: cx, y: cy)
    c.scaleBy(x: w / 200, y: w / 200)       // design space 200 wide, 200 tall, origin at center
    var pieces: [CGPath] = []
    for hx in [-52.0, 48.0] {
        var t = CGAffineTransform(translationX: hx, y: -66).rotated(by: 0.38)
        pieces.append(CGPath(ellipseIn: CGRect(x: -42, y: -31, width: 84, height: 62), transform: &t))
    }
    pieces.append(CGPath(rect: CGRect(x: -34, y: -66, width: 20, height: 150), transform: nil))
    pieces.append(CGPath(rect: CGRect(x: 66, y: -66, width: 20, height: 126), transform: nil))
    let beam = CGMutablePath()
    beam.move(to: CGPoint(x: -34, y: 104)); beam.addLine(to: CGPoint(x: 86, y: 78))
    beam.addLine(to: CGPoint(x: 86, y: 30)); beam.addLine(to: CGPoint(x: -34, y: 56))
    beam.closeSubpath()
    pieces.append(beam)
    let g = grad([(0xE2ECFF, 0), (0xA9B4FF, 0.5), (0x8F72FF, 1)])
    for pc in pieces {
        c.saveGState(); c.addPath(pc); c.clip()
        c.drawLinearGradient(g, start: CGPoint(x: -50, y: 110), end: CGPoint(x: 50, y: -100), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        c.restoreGState()
    }
    c.restoreGState()
}

func draw(_ c: CGContext, px: Int) {
    let small = px <= 32
    let mid = px <= 64
    // tile
    let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
    let tilePath = squircle(tile)
    if !small {
        shadowed(c, dy: 12, blur: 28, alpha: 0.42) {
            c.addPath(tilePath); c.setFillColor(col(0x4A3AD8)); c.fillPath()
        }
    }
    fill(c, tilePath, grad([(0x2F6BFF, 0), (0x5B2BD9, 1)]), from: CGPoint(x: 0, y: 924), to: CGPoint(x: 0, y: 100))
    // gentle top light
    c.saveGState(); c.addPath(tilePath); c.clip()
    c.drawRadialGradient(CGGradient(colorsSpace: space, colors: [col(0xFFFFFF, 0.30), col(0xFFFFFF, 0)] as CFArray, locations: [0, 1])!,
                         startCenter: CGPoint(x: 512, y: 960), startRadius: 0, endCenter: CGPoint(x: 512, y: 960), endRadius: 560, options: [])
    c.restoreGState()
    // inner hairline
    if !small {
        c.saveGState(); c.addPath(tilePath); c.clip()
        c.addPath(tilePath); c.setStrokeColor(col(0xFFFFFF, 0.18)); c.setLineWidth(3); c.strokePath()
        c.restoreGState()
    }

    // player
    let k: CGFloat = small ? 1.16 : (mid ? 1.08 : 1.0)
    c.saveGState()
    c.translateBy(x: 512, y: 512); c.scaleBy(x: k, y: k); c.translateBy(x: -512, y: -512)
    let body = CGRect(x: 312, y: 202, width: 400, height: 620)
    let bodyPath = rrect(body, 62)
    let draws: () -> Void = {
        fill(c, bodyPath, grad([(0xFFFFFF, 0), (0xEEF0F8, 1)]), from: CGPoint(x: 0, y: 822), to: CGPoint(x: 0, y: 202))
    }
    if small { draws() } else { shadowed(c, dy: 16, blur: 30, alpha: 0.45, draws) }
    if !small {
        c.saveGState(); c.addPath(bodyPath); c.clip()
        c.addPath(bodyPath); c.setStrokeColor(col(0xFFFFFF, 0.9)); c.setLineWidth(5); c.strokePath()
        c.restoreGState()
    }
    // screen
    let screen = CGRect(x: 348, y: 540, width: 328, height: 242)
    let screenPath = rrect(screen, 26)
    fill(c, screenPath, grad([(0x1B1F4A, 0), (0x0B0D26, 1)]), from: CGPoint(x: 0, y: 782), to: CGPoint(x: 0, y: 540))
    if !small {
        c.saveGState(); c.addPath(screenPath); c.clip()
        c.addPath(screenPath); c.setStrokeColor(col(0x000000, 0.35)); c.setLineWidth(6); c.strokePath()
        c.restoreGState()
    }
    note(c, cx: 512, cy: 656, w: small ? 215 : 190)
    // click wheel
    let wc = CGPoint(x: 512, y: 372)
    let ringR: CGFloat = 138
    let ring = CGPath(ellipseIn: CGRect(x: wc.x - ringR, y: wc.y - ringR, width: ringR * 2, height: ringR * 2), transform: nil)
    fill(c, ring, grad(small ? [(0xB9BED2, 0), (0xA2A8C0, 1)] : [(0xDCDFEA, 0), (0xC3C7D6, 1)]), from: CGPoint(x: 0, y: wc.y + ringR), to: CGPoint(x: 0, y: wc.y - ringR))
    if !small {
        c.saveGState(); c.addPath(ring); c.clip()
        c.addPath(ring); c.setStrokeColor(col(0x8E93AA, 0.35)); c.setLineWidth(4); c.strokePath()
        c.restoreGState()
    }
    let cr: CGFloat = 58
    let cp = CGPath(ellipseIn: CGRect(x: wc.x - cr, y: wc.y - cr, width: cr * 2, height: cr * 2), transform: nil)
    if small { c.addPath(cp); c.setFillColor(col(0xFFFFFF)); c.fillPath() }
    else {
        shadowed(c, dy: 3, blur: 6, alpha: 0.25) { fill(c, cp, grad([(0xFFFFFF, 0), (0xF1F2F8, 1)]), from: CGPoint(x: 0, y: wc.y + cr), to: CGPoint(x: 0, y: wc.y - cr)) }
    }
    c.restoreGState()
}

func render(px: Int) -> CGImage {
    let c = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.interpolationQuality = .high
    c.scaleBy(x: CGFloat(px) / 1024, y: CGFloat(px) / 1024)
    draw(c, px: px)
    return c.makeImage()!
}
func writePNG(_ img: CGImage, _ path: String) {
    let d = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(d, img, nil)
    guard CGImageDestinationFinalize(d) else { fatalError("cannot write \(path)") }
}

var args = Array(CommandLine.arguments.dropFirst())
var readme: String?
if let i = args.firstIndex(of: "--readme"), i + 1 < args.count { readme = args[i + 1]; args.removeSubrange(i...i + 1) }
guard let out = args.first else { print("usage: make-icon.swift <outfolder> [--readme <png>]"); exit(1) }
let fm = FileManager.default
let set = out + "/AppIcon.iconset"
try? fm.removeItem(atPath: set)
try fm.createDirectory(atPath: set, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    writePNG(render(px: base), "\(set)/icon_\(base)x\(base).png")
    writePNG(render(px: base * 2), "\(set)/icon_\(base)x\(base)@2x.png")
}
writePNG(render(px: 1024), out + "/icon-1024.png")
if let r = readme { writePNG(render(px: 512), r) }
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", set, "-o", out + "/AppIcon.icns"]
try p.run(); p.waitUntilExit()
exit(p.terminationStatus)
