import SwiftUI
// Draws the Y2 Sync app icon, light and dark: a big 2 with an arrow foot, whose slash is also the right arm of a Y.
// Usage: swift scripts/make-icon.swift <outfolder> [--readme <folder>]
// --readme also writes icon-light.png and icon-dark.png there, 512 px.
import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

let space = CGColorSpace(name: CGColorSpace.sRGB)!
func col(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: space, components: [CGFloat((hex >> 16) & 255) / 255, CGFloat((hex >> 8) & 255) / 255, CGFloat(hex & 255) / 255, a])!
}

struct Look {
    let name: String, tile, arm, two, edge: CGColor
    static let light = Look(name: "AppIcon", tile: col(0xF6F5F1), arm: col(0x111214), two: col(0x111214), edge: col(0x000000, 0.10))
    static let dark = Look(name: "AppIconDark", tile: col(0x111214), arm: col(0xF6F5F1), two: col(0xFF5A1F), edge: col(0xFFFFFF, 0.14))
}

/// The left arm of the Y.
let armPath: CGPath = {
    let p = CGMutablePath()
    p.move(to: CGPoint(x: 236, y: 286)); p.addLine(to: CGPoint(x: 458, y: 508))
    return p
}()
/// The 2: a round top, a slash at 45°, and a foot that ends in an arrow.
let twoPath: CGPath = {
    let p = CGMutablePath()
    p.addArc(center: CGPoint(x: 668, y: 350), radius: 128, startAngle: .pi, endAngle: .pi / 4, clockwise: false)
    let e = p.currentPoint, foot: CGFloat = 770, tip: CGFloat = 812, head: CGFloat = 84
    p.addLine(to: CGPoint(x: e.x - (foot - e.y), y: foot))
    p.addLine(to: CGPoint(x: tip, y: foot))
    p.move(to: CGPoint(x: tip - head, y: foot - head)); p.addLine(to: CGPoint(x: tip, y: foot)); p.addLine(to: CGPoint(x: tip - head, y: foot + head))
    return p
}()

/// Draws on a 1024 canvas. Icons 32 px and smaller get a bigger mark and no shadow.
func draw(_ c: CGContext, _ look: Look, px: Int) {
    let small = px <= 32
    c.translateBy(x: 0, y: 1024); c.scaleBy(x: 1, y: -1)        // y goes down from here
    let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
    let shape = Path(roundedRect: tile, cornerRadius: tile.width * 0.2237, style: .continuous).cgPath   // Apple's tile shape
    c.saveGState()
    if !small { c.setShadow(offset: CGSize(width: 0, height: -12 * CGFloat(px) / 1024), blur: 28 * CGFloat(px) / 1024, color: col(0x000000, 0.3)) }
    c.addPath(shape); c.setFillColor(look.tile); c.fillPath()
    c.restoreGState()
    c.saveGState(); c.addPath(shape); c.clip()
    c.addPath(shape); c.setStrokeColor(look.edge); c.setLineWidth(small ? 32 : 6); c.strokePath()
    c.restoreGState()

    let k: CGFloat = small ? 0.94 : 0.86
    c.translateBy(x: 512, y: 512); c.scaleBy(x: k, y: k); c.translateBy(x: -524, y: -538)   // the mark's middle
    c.setLineCap(.round); c.setLineJoin(.round); c.setLineWidth(76)
    c.addPath(armPath); c.setStrokeColor(look.arm); c.strokePath()
    c.addPath(twoPath); c.setStrokeColor(look.two); c.strokePath()
}

func render(_ look: Look, px: Int) -> CGImage {
    let c = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.scaleBy(x: CGFloat(px) / 1024, y: CGFloat(px) / 1024)
    draw(c, look, px: px)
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
guard let out = args.first else { print("usage: make-icon.swift <outfolder> [--readme <folder>]"); exit(1) }
let fm = FileManager.default
for look in [Look.light, .dark] {
    let set = "\(out)/\(look.name).iconset"
    try? fm.removeItem(atPath: set)
    try fm.createDirectory(atPath: set, withIntermediateDirectories: true)
    for base in [16, 32, 128, 256, 512] {
        writePNG(render(look, px: base), "\(set)/icon_\(base)x\(base).png")
        writePNG(render(look, px: base * 2), "\(set)/icon_\(base)x\(base)@2x.png")
    }
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
    p.arguments = ["-c", "icns", set, "-o", "\(out)/\(look.name).icns"]
    try p.run(); p.waitUntilExit()
    guard p.terminationStatus == 0 else { exit(p.terminationStatus) }
}
if let r = readme {
    writePNG(render(.light, px: 512), r + "/icon-light.png")
    writePNG(render(.dark, px: 512), r + "/icon-dark.png")
}
