import AppKit
import CoreText

/// Made-up record sleeves for `--demo`, drawn with CoreGraphics at 600x600.
/// Generic shapes only. Every picture is the same on every run.
enum DemoArt {
    struct RGB {
        var r: CGFloat, g: CGFloat, b: CGFloat
        init(_ hex: String) {
            let v = UInt32(hex.dropFirst(), radix: 16) ?? 0
            r = CGFloat((v >> 16) & 255) / 255; g = CGFloat((v >> 8) & 255) / 255; b = CGFloat(v & 255) / 255
        }
        init(r: CGFloat, g: CGFloat, b: CGFloat) { self.r = r; self.g = g; self.b = b }
        func cg(_ a: CGFloat = 1) -> CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: a) }
        func mix(_ o: RGB, _ t: CGFloat) -> RGB { RGB(r: r + (o.r - r) * t, g: g + (o.g - g) * t, b: b + (o.b - b) * t) }
        var light: Bool { 0.299 * r + 0.587 * g + 0.114 * b > 0.6 }
    }

    /// style: 0 swiss circles, 1 sunset hills, 2 rings, 3 jazz blocks, 4 orb, 5 serif, 6 waves,
    /// 7 night sea, 8 paper cut-outs, 9 blurred field, 10 brutalist type, 11 botanical, 12 checker floor, 13 arches.
    /// pal: five hex colors, meaning depends on the style. text: print the title and artist.
    struct Spec { var style: Int; var pal: [String]; var text = false; var v = 0 }

    // MARK: Random, hashing

    /// FNV-1a. Swift's own hash changes on every run.
    static func hash(_ s: String) -> UInt64 {
        var h: UInt64 = 0xcbf29ce484222325
        for b in s.utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
        return h
    }

    struct RNG {
        var s: UInt64
        init(_ seed: UInt64) { s = seed }
        mutating func next() -> UInt64 {
            s &+= 0x9E3779B97F4A7C15
            var z = s
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
            z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            return z ^ (z >> 31)
        }
        mutating func f() -> CGFloat { CGFloat(next() >> 11) / CGFloat(UInt64(1) << 53) }
        mutating func r(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * f() }
        mutating func i(_ n: Int) -> Int { Int(next() % UInt64(n)) }
    }

    // MARK: Drawing helpers

    static let space = CGColorSpace(name: CGColorSpace.sRGB)!
    static let box = CGRect(x: 0, y: 0, width: 600, height: 600)

    static func lin(_ c: CGContext, _ cols: [CGColor], _ locs: [CGFloat]? = nil, from: CGPoint, to: CGPoint) {
        guard let g = CGGradient(colorsSpace: space, colors: cols as CFArray, locations: locs) else { return }
        c.drawLinearGradient(g, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }
    static func rad(_ c: CGContext, _ cols: [CGColor], _ locs: [CGFloat]? = nil, at p: CGPoint, _ r0: CGFloat, _ r1: CGFloat, focus: CGPoint? = nil) {
        guard let g = CGGradient(colorsSpace: space, colors: cols as CFArray, locations: locs) else { return }
        c.drawRadialGradient(g, startCenter: focus ?? p, startRadius: r0, endCenter: p, endRadius: r1, options: [.drawsAfterEndLocation])
    }
    static func disc(_ c: CGContext, _ p: CGPoint, _ r: CGFloat) { c.fillEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)) }

    static func film(_ c: CGContext, _ amount: CGFloat, _ rng: inout RNG) {
        guard amount > 0 else { return }
        let n = 300
        var buf = [UInt8](repeating: 255, count: n * n * 4)
        var k = 0
        while k < n * n {
            var w = rng.next()
            for _ in 0..<8 where k < n * n {
                let v = UInt8(truncatingIfNeeded: w & 255); w >>= 8
                buf[k * 4] = v; buf[k * 4 + 1] = v; buf[k * 4 + 2] = v
                k += 1
            }
        }
        guard let prov = CGDataProvider(data: Data(buf) as CFData),
              let im = CGImage(width: n, height: n, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: n * 4, space: space,
                               bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: prov, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        else { return }
        c.saveGState()
        c.interpolationQuality = .none
        c.setBlendMode(.overlay); c.setAlpha(amount * 0.3)
        c.draw(im, in: box)
        c.restoreGState()
    }

    // MARK: Text

    static func face(_ name: String, _ size: CGFloat, fallback: NSFont.Weight = .bold) -> NSFont {
        NSFont(name: name, size: size) ?? .systemFont(ofSize: size, weight: fallback)
    }
    static func serif(_ size: CGFloat, _ w: NSFont.Weight = .bold) -> NSFont {
        let b = NSFont.systemFont(ofSize: size, weight: w)
        if let d = b.fontDescriptor.withDesign(.serif), let f = NSFont(descriptor: d, size: size) { return f }
        return b
    }
    static func rounded(_ size: CGFloat, _ w: NSFont.Weight = .semibold) -> NSFont {
        let b = NSFont.systemFont(ofSize: size, weight: w)
        if let d = b.fontDescriptor.withDesign(.rounded), let f = NSFont(descriptor: d, size: size) { return f }
        return b
    }

    static func attr(_ s: String, _ f: NSFont, _ col: CGColor, kern: CGFloat, line: CGFloat, align: NSTextAlignment) -> NSAttributedString {
        let p = NSMutableParagraphStyle()
        p.alignment = align; p.lineHeightMultiple = line; p.lineBreakMode = .byWordWrapping
        return NSAttributedString(string: s, attributes: [.font: f, .foregroundColor: NSColor(cgColor: col) ?? .black, .kern: kern, .paragraphStyle: p])
    }
    static func measure(_ s: String, _ f: NSFont, w: CGFloat, kern: CGFloat = 0, line: CGFloat = 1) -> CGFloat {
        let a = attr(s, f, CGColor(gray: 0, alpha: 1), kern: kern, line: line, align: .left)
        return ceil(a.boundingRect(with: CGSize(width: w, height: 10_000), options: [.usesLineFragmentOrigin]).height)
    }
    /// Largest size (stepping down from `start`) where the text fits the box and no word is wider than the box.
    static func fit(_ s: String, w: CGFloat, h: CGFloat, start: CGFloat, kern: CGFloat = 0, line: CGFloat = 1, _ make: (CGFloat) -> NSFont) -> NSFont {
        var size = start
        while size > 10 {
            let f = make(size)
            let widest = s.split(whereSeparator: { $0 == " " || $0 == "\n" }).map {
                attr(String($0), f, CGColor(gray: 0, alpha: 1), kern: kern, line: 1, align: .left).size().width
            }.max() ?? 0
            if widest <= w, measure(s, f, w: w, kern: kern, line: line) <= h { return f }
            size -= 2
        }
        return make(10)
    }
    /// Draws text hanging from `top` (y up). Returns its height.
    @discardableResult
    static func put(_ c: CGContext, _ s: String, _ f: NSFont, _ col: CGColor, x: CGFloat, top: CGFloat, w: CGFloat,
                    kern: CGFloat = 0, line: CGFloat = 1, align: NSTextAlignment = .left) -> CGFloat {
        let a = attr(s, f, col, kern: kern, line: line, align: align)
        let h = ceil(a.boundingRect(with: CGSize(width: w, height: 10_000), options: [.usesLineFragmentOrigin]).height)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
        a.draw(with: CGRect(x: x, y: top - h, width: w, height: h), options: [.usesLineFragmentOrigin])
        NSGraphicsContext.restoreGraphicsState()
        return h
    }

    // MARK: One cover

    static func render(_ sp: Spec, title: String, artist: String) -> NSImage? {
        guard let c = CGContext(data: nil, width: 600, height: 600, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        var g = RNG(hash(title + "|" + artist))
        let p = sp.pal.map { RGB($0) }
        var grain: CGFloat = 0.3
        switch sp.style {
        case 0: swiss(c, p, sp, title, artist, &g); grain = 0.2
        case 1: sunset(c, p, sp, title, artist, &g); grain = 0.35
        case 2: rings(c, p, sp, title, artist); grain = 0.3
        case 3: jazz(c, p, sp, title, artist); grain = 0.3
        case 4: orb(c, p, sp, title, artist); grain = 0.5
        case 5: serifTitle(c, p, sp, title, artist); grain = 0.25
        case 6: waves(c, p, sp, title, artist); grain = 0.15
        case 7: night(c, p, sp, title, artist, &g); grain = 0.4
        case 8: cutouts(c, p, sp, title, artist); grain = 0.55
        case 9: blur(c, p, sp, title, artist, &g); grain = 0.55
        case 10: brutal(c, p, sp, title, artist); grain = 0.35
        case 11: botanical(c, p, sp, title, artist, &g); grain = 0.3
        case 12: checker(c, p, sp, title, artist); grain = 0.3
        default: arches(c, p, sp, title, artist); grain = 0.3
        }
        film(c, grain, &g)
        guard let im = c.makeImage() else { return nil }
        return NSImage(cgImage: im, size: NSSize(width: 600, height: 600))
    }

    /// Draws every cover at once. Same order out as in.
    static func renderAll(_ jobs: [(Spec, String, String)]) -> [NSImage?] {
        var out = [NSImage?](repeating: nil, count: jobs.count)
        out.withUnsafeMutableBufferPointer { buf in
            let base = buf.baseAddress!
            DispatchQueue.concurrentPerform(iterations: jobs.count) { i in
                base[i] = render(jobs[i].0, title: jobs[i].1, artist: jobs[i].2)
            }
        }
        return out
    }

    /// Small title and artist under or over a picture, in the style's own face.
    static func caption(_ c: CGContext, _ t: String, _ a: String, _ col: CGColor, x: CGFloat = 36, top: CGFloat, w: CGFloat = 528,
                        _ make: (CGFloat) -> NSFont, size: CGFloat = 28, align: NSTextAlignment = .left) {
        let f = fit(t, w: w, h: size * 2.4, start: size, make)
        let h = put(c, t, f, col, x: x, top: top, w: w, align: align)
        put(c, a.uppercased(), face("HelveticaNeue-Medium", 13), col.copy(alpha: 0.8) ?? col, x: x, top: top - h - 6, w: w, kern: 2.4, align: align)
    }

    // 0
    static func swiss(_ c: CGContext, _ p: [RGB], _ sp: Spec, _ t: String, _ a: String, _ g: inout RNG) {
        c.setFillColor(p[0].cg()); c.fill(box)
        let m: CGFloat = 36, cell = (600 - 2 * m) / 4
        let rows = sp.text ? 3 : 4
        for r in 0..<rows {
            for k in 0..<4 {
                let x = m + CGFloat(k) * cell, y = 600 - m - CGFloat(r + 1) * cell
                c.setFillColor(p[1 + g.i(3)].cg()); c.setStrokeColor(p[1 + g.i(3)].cg())
                let corner = [CGPoint(x: x, y: y), CGPoint(x: x + cell, y: y), CGPoint(x: x + cell, y: y + cell), CGPoint(x: x, y: y + cell)]
                let q = g.i(4)
                switch g.i(8) {
                case 0, 1: disc(c, CGPoint(x: x + cell / 2, y: y + cell / 2), cell / 2)
                case 2, 3:
                    c.move(to: corner[q]); c.addArc(center: corner[q], radius: cell, startAngle: CGFloat(q) * .pi / 2, endAngle: CGFloat(q + 1) * .pi / 2, clockwise: false); c.fillPath()
                case 4:
                    let mid = [CGPoint(x: x + cell / 2, y: y), CGPoint(x: x + cell, y: y + cell / 2), CGPoint(x: x + cell / 2, y: y + cell), CGPoint(x: x, y: y + cell / 2)]
                    c.move(to: mid[q]); c.addArc(center: mid[q], radius: cell / 2, startAngle: CGFloat(q) * .pi / 2 + .pi / 2, endAngle: CGFloat(q) * .pi / 2 + 1.5 * .pi, clockwise: false); c.fillPath()
                case 5:
                    c.setLineWidth(cell * 0.14)
                    c.strokeEllipse(in: CGRect(x: x + cell * 0.14, y: y + cell * 0.14, width: cell * 0.72, height: cell * 0.72))
                case 6: disc(c, CGPoint(x: x + cell / 2, y: y + cell / 2), cell * 0.16)
                default: break
                }
            }
        }
        if sp.text { caption(c, t, a, p[4].cg(), top: 600 - m - 3 * cell - 28, { face("HelveticaNeue-Medium", $0) }, size: 32) }
    }

    // 1
    static func sunset(_ c: CGContext, _ p: [RGB], _ sp: Spec, _ t: String, _ a: String, _ g: inout RNG) {
        lin(c, [p[0].cg(), p[0].mix(p[1], 0.55).cg(), p[1].cg()], [0, 0.55, 1], from: CGPoint(x: 0, y: 600), to: CGPoint(x: 0, y: 220))
        c.setFillColor(p[1].cg()); c.fill(CGRect(x: 0, y: 0, width: 600, height: 230))
        let sun = CGPoint(x: sp.v == 1 ? 390 : 270, y: 310)
        rad(c, [p[2].cg(0.6), p[2].cg(0)], at: sun, 40, 300)
        c.setFillColor(p[2].cg()); disc(c, sun, 105)
        let ph = g.r(0, 6), ph2 = g.r(0, 6)
        for i in 0..<5 {
            let tt = CGFloat(i) / 4
            let col = p[3].mix(p[4], tt)
            let base = 250 - CGFloat(i) * 48, amp = 26 + CGFloat(i) * 7
            let path = CGMutablePath()
            path.move(to: CGPoint(x: 0, y: 0))
            var x: CGFloat = 0
            while x <= 600 {
                let y = base + amp * sin(x * 0.0105 + ph + CGFloat(i) * 1.7) + amp * 0.45 * sin(x * 0.027 + ph2 + CGFloat(i))
                path.addLine(to: CGPoint(x: x, y: y)); x += 4
            }
            path.addLine(to: CGPoint(x: 600, y: 0)); path.closeSubpath()
            c.saveGState(); c.addPath(path); c.clip()
            lin(c, [col.mix(p[1], 0.5).cg(), col.cg()], from: CGPoint(x: 0, y: base + amp * 1.4), to: CGPoint(x: 0, y: base - 120))
            c.restoreGState()
        }
        if sp.text { caption(c, t, a, p[2].cg(), top: 560, { face("AvenirNext-DemiBold", $0) }, size: 30) }
    }

    // 2
    static func rings(_ c: CGContext, _ p: [RGB], _ sp: Spec, _ t: String, _ a: String) {
        c.setFillColor(p[0].cg()); c.fill(box)
        let R: CGFloat = sp.text ? 225 : 262
        let cen = CGPoint(x: 300, y: sp.text ? 352 : 300)
        let cols = [p[1], p[2], p[3], p[0].mix(p[1], 0.2)]
        let n = 15
        let dx: CGFloat = sp.v == 1 ? -5 : 5, dy: CGFloat = 3.5
        for i in 0..<n {
            let r = R * pow(1 - CGFloat(i) / CGFloat(n), 1.15)
            c.setFillColor(cols[i % 4].cg())
            disc(c, CGPoint(x: cen.x + dx * CGFloat(i), y: cen.y + dy * CGFloat(i)), r)
        }
        c.setFillColor(p[0].cg()); disc(c, CGPoint(x: cen.x + dx * CGFloat(n), y: cen.y + dy * CGFloat(n)), 6)
        if sp.text { caption(c, t, a, p[4].cg(), top: 108, { serif($0, .bold) }, size: 32) }
    }

    // 3
    static func jazz(_ c: CGContext, _ p: [RGB], _ sp: Spec, _ t: String, _ a: String) {
        c.setFillColor(p[0].cg()); c.fill(box)
        let top = sp.v == 1
        c.setFillColor(p[1].cg()); c.fill(CGRect(x: 0, y: top ? 410 : 0, width: 600, height: top ? 190 : 190))
        c.setFillColor(p[2].cg()); c.fill(CGRect(x: 480, y: top ? 456 : 52, width: 84, height: 84))
        let title = t.uppercased().replacingOccurrences(of: " ", with: "\n")
        let ttop: CGFloat = top ? 380 : 566, th: CGFloat = top ? 215 : 330
        let f = fit(title, w: 528, h: th, start: 150, line: 0.86) { face("HelveticaNeue-CondensedBlack", $0) }
        put(c, title, f, p[4].cg(), x: 36, top: ttop, w: 528, kern: -1, line: 0.86)
        put(c, a.uppercased(), face("Futura-Medium", 20), p[3].cg(), x: 36, top: top ? 560 : 150, w: 420, kern: 5)
        put(c, "STEREO", face("Futura-Medium", 11), p[3].cg(0.7), x: 36, top: top ? 520 : 114, w: 200, kern: 4)
    }

    // 4
    static func orb(_ c: CGContext, _ p: [RGB], _ sp: Spec, _ t: String, _ a: String) {
        lin(c, [p[0].cg(), p[1].cg()], from: CGPoint(x: 0, y: 600), to: CGPoint(x: 0, y: 0))
        let o = CGPoint(x: 300, y: sp.text ? 340 : 300)
        rad(c, [p[2].cg(0.45), p[2].cg(0)], at: o, 100, 330)
        c.saveGState()
        c.addEllipse(in: CGRect(x: o.x - 165, y: o.y - 165, width: 330, height: 330)); c.clip()
        rad(c, [p[2].cg(), p[2].mix(p[3], 0.5).cg(), p[3].cg(), p[3].mix(p[0], 0.5).cg()], [0, 0.3, 0.7, 1],
            at: o, 0, 250, focus: CGPoint(x: o.x - 55, y: o.y + 60))
        c.restoreGState()
        if sp.text {
            put(c, t, rounded(24, .semibold), p[2].cg(0.95), x: 36, top: 112, w: 528, align: .center)
            put(c, a.uppercased(), face("HelveticaNeue-Medium", 12), p[2].cg(0.7), x: 36, top: 80, w: 528, kern: 3, align: .center)
        }
    }

    // 5
    static func serifTitle(_ c: CGContext, _ p: [RGB], _ sp: Spec, _ t: String, _ a: String) {
        c.setFillColor(p[0].cg()); c.fill(box)
        let ink = p[4].cg()
        if sp.v == 0 {
            c.setFillColor(p[1].cg()); disc(c, CGPoint(x: 405, y: 410), 135)
            c.setFillColor(p[2].cg()); disc(c, CGPoint(x: 405, y: 410), 52)
            let f = fit(t, w: 528, h: 172, start: 110, line: 0.9) { face("Didot-Bold", $0) }
            put(c, t, f, ink, x: 36, top: 268, w: 528, line: 0.9)
            c.setFillColor(ink); c.fill(CGRect(x: 36, y: 86, width: 528, height: 1.5))
            put(c, a.uppercased(), face("HelveticaNeue-Medium", 14), ink, x: 36, top: 70, w: 528, kern: 4)
        } else {
            c.setFillColor(ink); c.fill(CGRect(x: 60, y: 520, width: 480, height: 1.5)); c.fill(CGRect(x: 60, y: 527, width: 480, height: 1.5))
            c.fill(CGRect(x: 60, y: 72, width: 480, height: 1.5)); c.fill(CGRect(x: 60, y: 79, width: 480, height: 1.5))
            let f = fit(t, w: 440, h: 230, start: 96, line: 0.92) { serif($0, .black) }
            let h = measure(t, f, w: 440, line: 0.92)
            put(c, t, f, ink, x: 80, top: 300 + h / 2 + 20, w: 440, line: 0.92, align: .center)
            c.setFillColor(p[1].cg()); disc(c, CGPoint(x: 300, y: 482), 14)
            put(c, a.uppercased(), face("HelveticaNeue-Medium", 14), ink, x: 60, top: 180, w: 480, kern: 5, align: .center)
        }
    }

    // 6
    static func waves(_ c: CGContext, _ p: [RGB], _ sp: Spec, _ t: String, _ a: String) {
        c.setFillColor(p[0].cg()); c.fill(box)
        let cols = [p[1], p[0], p[2], p[0]]
        let lines = 30, step: CGFloat = 22
        func y(_ i: Int, _ x: CGFloat) -> CGFloat {
            let env = exp(-pow(x - (sp.v == 1 ? 200 : 380), 2) / (2 * 150 * 150))
            return -20 + CGFloat(i) * step + 62 * env * sin(2 * .pi * x / 330 + CGFloat(i) * 0.13)
        }
        for i in 0..<lines {
            let path = CGMutablePath()
            path.move(to: CGPoint(x: -4, y: y(i, -4)))
            var x: CGFloat = 0
            while x <= 604 { path.addLine(to: CGPoint(x: x, y: y(i, x))); x += 4 }
            x = 604
            while x >= -4 { path.addLine(to: CGPoint(x: x, y: y(i + 1, x))); x -= 4 }
            path.closeSubpath()
            c.setFillColor(cols[i % 4].cg()); c.addPath(path); c.fillPath()
        }
        if sp.text {
            c.setFillColor(p[0].cg()); c.fill(CGRect(x: 36, y: 36, width: 300, height: 92))
            caption(c, t, a, p[4].cg(), x: 48, top: 118, w: 276, { face("Futura-Bold", $0) }, size: 26)
        }
    }

    // 7
    static func night(_ c: CGContext, _ p: [RGB], _ sp: Spec, _ t: String, _ a: String, _ g: inout RNG) {
        let hz: CGFloat = 250
        lin(c, [p[0].cg(), p[1].cg()], from: CGPoint(x: 0, y: 600), to: CGPoint(x: 0, y: hz))
        for _ in 0..<150 {
            let r = g.r(0.6, 2.0)
            c.setFillColor(p[2].cg(g.r(0.25, 0.9)))
            disc(c, CGPoint(x: g.r(0, 600), y: g.r(hz + 30, 600)), r)
        }
        let m = CGPoint(x: sp.v == 1 ? 200 : 390, y: 400)
        rad(c, [p[2].cg(0.4), p[2].cg(0)], at: m, 50, 260)
        c.setFillColor(p[2].cg()); disc(c, m, 58)
        if sp.v == 1 {
            c.setFillColor(p[0].mix(p[1], 0.38).cg()); disc(c, CGPoint(x: m.x + 26, y: m.y + 14), 52)
        }
        c.saveGState(); c.clip(to: CGRect(x: 0, y: 0, width: 600, height: hz))
        lin(c, [p[3].cg(), p[4].cg()], from: CGPoint(x: 0, y: hz), to: CGPoint(x: 0, y: 0))
        c.restoreGState()
        c.setFillColor(p[2].cg(0.35)); c.fill(CGRect(x: 0, y: hz - 1, width: 600, height: 2))
        for k in 0..<26 {
            let yy = hz - 8 - CGFloat(k) * 9.5
            let w = (14 + CGFloat(k) * 4.4) * g.r(0.6, 1.2)
            c.setFillColor(p[2].cg(max(0.05, 0.75 - CGFloat(k) * 0.03)))
            c.fill(CGRect(x: m.x + g.r(-14, 14) - w / 2, y: yy, width: w, height: 2.5 + CGFloat(k) * 0.12))
        }
        if sp.text { caption(c, t, a, p[2].cg(0.95), top: 560, { serif($0, .medium) }, size: 30) }
    }

    // 8
    static func cutouts(_ c: CGContext, _ p: [RGB], _ sp: Spec, _ t: String, _ a: String) {
        c.setFillColor(p[0].cg()); c.fill(box)
        let f: CGFloat = sp.v == 1 ? -1 : 1
        func X(_ x: CGFloat) -> CGFloat { sp.v == 1 ? 600 - x : x }
        func shadowed(_ draw: () -> Void) {
            c.saveGState()
            c.setShadow(offset: CGSize(width: 5 * f, height: -8), blur: 12, color: CGColor(gray: 0, alpha: 0.32))
            draw()
            c.restoreGState()
        }
        shadowed { c.setFillColor(p[1].cg()); disc(c, CGPoint(x: X(210), y: 330), 150) }
        shadowed {
            c.saveGState()
            c.translateBy(x: X(410), y: 215); c.rotate(by: 0.38 * f)
            c.setFillColor(p[2].cg()); c.fill(CGRect(x: -125, y: -125, width: 250, height: 250))
            c.restoreGState()
        }
        shadowed {
            c.setFillColor(p[3].cg())
            c.move(to: CGPoint(x: X(120), y: 80)); c.addArc(center: CGPoint(x: X(210), y: 80), radius: 90, startAngle: .pi, endAngle: 0, clockwise: f > 0 ? true : true); c.fillPath()
        }
        shadowed {
            c.setFillColor(p[4].cg())
            c.move(to: CGPoint(x: X(470), y: 560)); c.addLine(to: CGPoint(x: X(560), y: 400)); c.addLine(to: CGPoint(x: X(380), y: 410)); c.closePath(); c.fillPath()
        }
        shadowed { c.setFillColor(p[0].mix(.init("#ffffff"), 0.55).cg()); disc(c, CGPoint(x: X(300), y: 400), 36) }
        if sp.text { put(c, t, serif(30, .heavy), p[4].cg(), x: 36, top: 566, w: 300) ; put(c, a.uppercased(), face("HelveticaNeue-Medium", 12), p[4].cg(0.8), x: 36, top: 530, w: 300, kern: 2.4) }
    }

    // 9
    static func blur(_ c: CGContext, _ p: [RGB], _ sp: Spec, _ t: String, _ a: String, _ g: inout RNG) {
        lin(c, [p[0].cg(), p[0].mix(p[1], 0.5).cg()], from: CGPoint(x: 0, y: 600), to: CGPoint(x: 0, y: 0))
        let cols = [p[1], p[2], p[3], p[1], p[2], p[3].mix(p[2], 0.5)]
        for col in cols {
            let at = CGPoint(x: g.r(40, 560), y: g.r(60, 560))
            rad(c, [col.cg(0.9), col.cg(0.45), col.cg(0)], [0, 0.45, 1], at: at, 0, g.r(170, 300))
        }
        for _ in 0..<9 {
            let at = CGPoint(x: g.r(40, 560), y: g.r(40, 560)), r = g.r(14, 44)
            rad(c, [CGColor(gray: 1, alpha: g.r(0.05, 0.14)), CGColor(gray: 1, alpha: 0)], at: at, r * 0.6, r)
        }
        rad(c, [CGColor(gray: 0, alpha: 0), CGColor(gray: 0, alpha: 0.4)], at: CGPoint(x: 300, y: 300), 260, 460)
        if sp.text { put(c, t.lowercased(), face("AvenirNext-Medium", 28), CGColor(gray: 1, alpha: 0.92), x: 36, top: 84, w: 528); put(c, a.lowercased(), face("AvenirNext-Regular", 15), CGColor(gray: 1, alpha: 0.7), x: 36, top: 46, w: 528) }
    }

    // 10
    static func brutal(_ c: CGContext, _ p: [RGB], _ sp: Spec, _ t: String, _ a: String) {
        let inv = sp.v == 1
        let paper = inv ? p[4] : p[0], ink = inv ? p[0] : p[4]
        c.setFillColor(paper.cg()); c.fill(box)
        let title = t.uppercased().replacingOccurrences(of: " ", with: "\n")
        let f = fit(title, w: 528, h: 380, start: 190, line: 0.84) { face("HelveticaNeue-CondensedBlack", $0) }
        put(c, title, f, ink.cg(), x: 32, top: 574, w: 540, kern: -2, line: 0.84)
        c.setFillColor(ink.cg()); c.fill(CGRect(x: 36, y: 132, width: 528, height: 12))
        put(c, a.uppercased(), face("Menlo-Bold", 17), ink.cg(), x: 36, top: 112, w: 400, kern: 1)
        c.setFillColor(p[1].cg()); c.fill(CGRect(x: 500, y: 36, width: 64, height: 64))
    }

    // 11
    static func botanical(_ c: CGContext, _ p: [RGB], _ sp: Spec, _ t: String, _ a: String, _ g: inout RNG) {
        c.setFillColor(p[0].cg()); c.fill(box)
        c.setFillColor(p[3].cg()); disc(c, CGPoint(x: sp.v == 1 ? 190 : 410, y: 385), 150)
        func leaf(at: CGPoint, angle: CGFloat, len: CGFloat) {
            c.saveGState()
            c.translateBy(x: at.x, y: at.y); c.rotate(by: angle)
            c.move(to: .zero)
            c.addQuadCurve(to: CGPoint(x: len, y: 0), control: CGPoint(x: len * 0.45, y: len * 0.42))
            c.addQuadCurve(to: .zero, control: CGPoint(x: len * 0.55, y: -len * 0.42))
            c.fillPath()
            c.restoreGState()
        }
        let stems = 5
        for s in 0..<stems {
            let front = s % 2 == 1
            let col = front ? p[1] : p[2]
            let bx = 60 + CGFloat(s) * 120 + g.r(-20, 20), tip = CGPoint(x: bx + g.r(-110, 110), y: g.r(270, 500))
            let ctl = CGPoint(x: bx + (tip.x - bx) * 0.2, y: tip.y * 0.55)
            let b = CGPoint(x: bx, y: -10)
            func pt(_ t: CGFloat) -> CGPoint {
                let u = 1 - t
                return CGPoint(x: u * u * b.x + 2 * u * t * ctl.x + t * t * tip.x, y: u * u * b.y + 2 * u * t * ctl.y + t * t * tip.y)
            }
            c.setStrokeColor(col.cg()); c.setLineWidth(front ? 5 : 4)
            c.move(to: b); c.addQuadCurve(to: tip, control: ctl); c.strokePath()
            c.setFillColor(col.cg())
            var t: CGFloat = 0.12, side: CGFloat = 1
            while t < 1 {
                let a0 = pt(t), a1 = pt(min(1, t + 0.02))
                let ang = atan2(a1.y - a0.y, a1.x - a0.x)
                leaf(at: a0, angle: ang + side * 0.85, len: 105 * (1.08 - t * 0.55) * g.r(0.85, 1.1))
                side = -side; t += 0.075
            }
            leaf(at: tip, angle: atan2(tip.y - ctl.y, tip.x - ctl.x), len: 60)
        }
        if sp.text { put(c, t, serif(30, .semibold), p[4].cg(), x: 36, top: 566, w: 330); put(c, a.uppercased(), face("HelveticaNeue-Medium", 12), p[4].cg(0.8), x: 36, top: 528, w: 330, kern: 2.4) }
    }

    // 12
    static func checker(_ c: CGContext, _ p: [RGB], _ sp: Spec, _ t: String, _ a: String) {
        let hz: CGFloat = sp.v == 1 ? 330 : 290
        lin(c, [p[0].cg(), p[1].cg()], from: CGPoint(x: 0, y: 600), to: CGPoint(x: 0, y: hz))
        let sun = CGPoint(x: 300, y: hz + 6)
        rad(c, [p[4].cg(0.5), p[4].cg(0)], at: sun, 30, 260)
        c.setFillColor(p[4].cg()); disc(c, sun, 100)
        c.saveGState(); c.clip(to: CGRect(x: 0, y: 0, width: 600, height: hz))
        c.setFillColor(p[2].cg()); c.fill(box)
        let zs: [CGFloat] = [0.3] + (1...70).map { CGFloat($0) }
        let f: CGFloat = 250, h: CGFloat = 0.85
        for k in 0..<(zs.count - 1) {
            let z0 = zs[k], z1 = zs[k + 1]
            let y0 = hz - f * h / z0, y1 = hz - f * h / z1
            for i in -24..<24 where (i + k) % 2 != 0 {
                let x = CGFloat(i)
                c.setFillColor(p[3].cg())
                c.move(to: CGPoint(x: 300 + x * f / z0, y: y0)); c.addLine(to: CGPoint(x: 300 + (x + 1) * f / z0, y: y0))
                c.addLine(to: CGPoint(x: 300 + (x + 1) * f / z1, y: y1)); c.addLine(to: CGPoint(x: 300 + x * f / z1, y: y1))
                c.closePath(); c.fillPath()
            }
        }
        lin(c, [p[1].cg(0), p[1].cg(0.15), p[1].cg(0.95)], [0, 0.55, 1], from: CGPoint(x: 0, y: 0), to: CGPoint(x: 0, y: hz))
        c.restoreGState()
        if sp.text {
            put(c, t.uppercased(), face("Futura-Bold", 30), p[4].cg(), x: 36, top: 566, w: 528, kern: 3)
            put(c, a.uppercased(), face("Futura-Medium", 13), p[4].cg(0.85), x: 36, top: 520, w: 528, kern: 4)
        }
    }

    // 13
    static func arches(_ c: CGContext, _ p: [RGB], _ sp: Spec, _ t: String, _ a: String) {
        c.setFillColor(p[0].cg()); c.fill(box)
        let cols = [p[1], p[2], p[3], p[4]]
        let cen = CGPoint(x: sp.v == 1 ? 210 : 300, y: sp.text ? 90 : 170)
        for i in 0..<7 {
            let r = 290 - CGFloat(i) * 40
            c.setFillColor((i == 6 ? p[0] : cols[i % 4]).cg())
            c.move(to: CGPoint(x: cen.x - r, y: cen.y)); c.addArc(center: cen, radius: r, startAngle: .pi, endAngle: 0, clockwise: true)
            c.addLine(to: CGPoint(x: cen.x + r, y: 0)); c.addLine(to: CGPoint(x: cen.x - r, y: 0)); c.closePath(); c.fillPath()
        }
        if sp.text {
            let ink = (p[0].light ? RGB("#1c1a1a") : RGB("#f7f1e6")).cg()
            put(c, t, serif(32, .heavy), ink, x: 36, top: 566, w: 400)
            put(c, a.uppercased(), face("HelveticaNeue-Medium", 12), ink.copy(alpha: 0.8) ?? ink, x: 36, top: 528, w: 400, kern: 2.4)
        }
    }
}
