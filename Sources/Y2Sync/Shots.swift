import AppKit

/// `--demo --shots <folder> [--look light|dark] [--only name,name] [--size 1180x780] [--shadow] [--width 1600]`:
/// the app takes pictures of its own window, then quits. See scripts/screenshots.sh.
enum Shots {
    private static func arg(_ name: String) -> String? {
        let a = CommandLine.arguments
        return a.firstIndex(of: name).flatMap { $0 + 1 < a.count ? a[$0 + 1] : nil }
    }

    /// What to show for each picture.
    static let scenes: [(name: String, set: (AppModel) -> Void)] = [
        ("albums", { $0.go(.albums) }),
        ("album", { $0.go(.albums); if let a = $0.library.first(where: { $0.pendingCount == 0 }) { $0.open(a) } }),
        ("album-fixes", { $0.go(.albums); if let a = $0.library.first(where: { $0.pendingCount > 0 }) { $0.open(a) } }),
        ("artists", { $0.go(.artists); $0.artist = "mara lindqvist" }),
        ("songs", { $0.go(.songs) }),
        ("add", { $0.go(.add) }),
        ("fixes", { $0.go(.fixes) }),
        ("info", { $0.go(.info) }),
        ("found", { $0.go(.info); if let a = $0.library.first(where: { !$0.hasArt }) { $0.askLookup([a]) } }),
        ("found-all", { $0.go(.info); $0.askLookup($0.tidy(.info)) }),
        ("alert-lookup", { $0.confirmLookup = $0.tidy(.info) }),
        ("duplicates", { $0.go(.duplicates) }),
        ("sheet-edit", { $0.go(.albums); $0.editing = $0.library.first }),
        ("sheet-song", { $0.go(.albums); $0.editingSong = $0.library.first?.tracks.first }),
        ("sheet-review", { $0.reviewing = $0.library.first { $0.pendingCount > 0 } }),
        ("sheet-add", { $0.go(.add); $0.showSync = true }),
        ("sheet-problem", { $0.go(.albums); $0.problem = .init(title: "Some songs weren't saved", note: "Saved 12 songs. These were left as they were:", lines: ["01 Song.flac: The USB link dropped.", "02 Song.flac: The USB link dropped."]) }),
        ("alert-save", { $0.askSave($0.library, applying: true) }),
        ("alert-delete", { $0.askDelete($0.library[0].tracks) }),
        ("add-empty", { $0.go(.add); $0.closeFolder() }),
        ("job", { $0.go(.albums); $0.job.begin("Adding to your Y2", bytes: 900_000_000, items: 34); $0.job.name("07 Song.flac"); $0.job.add(380_000_000) }),
        ("syncing", { $0.go(.add); $0.showSync = true; $0.syncer.running = true; $0.syncer.sent = 14
            $0.syncer.log = (1...14).map { .init(ok: true, text: "Song \($0).flac  (checked)") } }),
        ("synced", { $0.job.finish(); $0.showSync = true; $0.syncer.running = false; $0.syncer.finished = true; $0.syncer.sent = 34
            $0.syncer.log = (1...34).map { .init(ok: true, text: "Song \($0).flac  (checked)") } }),
        ("no-player", { $0.syncer.finished = false; $0.library = []; $0.device.state = .absent; $0.go(.albums) }),
        ("player-error", { $0.device.state = .error("The player is plugged in but did not answer. Unplug it and try again."); $0.go(.albums) }),
        ("no-music", { $0.device.state = .ready; $0.go(.albums) }),
    ]

    static func start(_ m: AppModel) {
        guard let dir = arg("--shots") else { return }
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        if let l = arg("--look") { NSApp.appearance = NSAppearance(named: l == "dark" ? .darkAqua : .aqua) }
        let only = arg("--only").map { Set($0.split(separator: ",").map(String.init)) }
        // With a real library, only pages to look at: never pop-ups, which could change things.
        let safe: Set<String> = ["albums", "album", "artists", "songs", "fixes", "info", "duplicates"]
        let list = scenes.filter { (only?.contains($0.name) ?? true) && (Demo.on || safe.contains($0.name)) }
        let size = (arg("--size") ?? "1180x780").split(separator: "x").compactMap { Double($0) }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1))
            guard let win = NSApp.windows.first(where: { $0.isVisible && $0.canBecomeMain }) else { print("no window"); exit(1) }
            if size.count == 2 { win.setFrame(NSRect(x: 80, y: 80, width: size[0], height: size[1]), display: true) }
            for _ in 0..<600 where !Demo.on && m.library.isEmpty { try? await Task.sleep(for: .seconds(0.1)) }
            for s in list {
                m.showSync = false; m.editing = nil; m.editingSong = nil; m.reviewing = nil; m.problem = nil; m.confirmSave = nil; m.confirmDelete = []; m.confirmLookup = []
                try? await Task.sleep(for: .seconds(0.7))
                s.set(m)
                try? await Task.sleep(for: .seconds(s.name.hasPrefix("found") ? 5 : 1.8))
                // Buttons and window dots go gray when another app is in front.
                for _ in 0..<20 where !NSApp.isActive {
                    NSApp.activate(ignoringOtherApps: true); NSRunningApplication.current.activate(options: [.activateAllWindows])
                    win.makeKeyAndOrderFront(nil)
                    try? await Task.sleep(for: .seconds(0.3))
                }
                // The window can be moved or come out small while the screen changes; every picture must be the same size.
                if size.count == 2, win.frame.size != NSSize(width: size[0], height: size[1]) {
                    win.setFrame(NSRect(x: 80, y: 80, width: size[0], height: size[1]), display: true)
                    try? await Task.sleep(for: .seconds(1))
                }
                let wide = Int(win.frame.width * win.backingScaleFactor)
                for _ in 0..<10 where image(win)?.width != wide { try? await Task.sleep(for: .seconds(0.5)) }
                guard image(win)?.width == wide else { print("FAIL \(s.name): wrong size"); exit(1) }
                if !NSApp.isActive { print("gray \(s.name): another app is in front") }
                let ok = capture(win, to: URL(fileURLWithPath: dir).appendingPathComponent(s.name + ".png"))
                print(ok ? "ok   \(s.name)" : "FAIL \(s.name)")
                if !ok { exit(1) }
            }
            exit(0)
        }
    }

    /// `--shadow`: a soft drop shadow on a transparent margin. `--width N`: scaled down to at most N pixels wide.
    private static func finish(_ im: CGImage) -> CGImage? {
        var img = im
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let info = CGImageAlphaInfo.premultipliedLast.rawValue
        if CommandLine.arguments.contains("--shadow") {
            let m = Int(Double(im.width) * 0.045)
            guard let c = CGContext(data: nil, width: im.width + 2 * m, height: im.height + 2 * m, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: info) else { return nil }
            c.setShadow(offset: CGSize(width: 0, height: -Double(m) * 0.3), blur: Double(m) * 0.55, color: CGColor(gray: 0, alpha: 0.38))
            c.draw(im, in: CGRect(x: m, y: m, width: im.width, height: im.height))
            guard let r = c.makeImage() else { return nil }
            img = r
        }
        if let w = arg("--width").flatMap({ Int($0) }), img.width > w {
            let h = img.height * w / img.width
            guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: info) else { return nil }
            c.interpolationQuality = .high
            c.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
            guard let r = c.makeImage() else { return nil }
            img = r
        }
        return img
    }

    private typealias ListImage = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
    /// Apps may picture their own windows without asking. The call is still there but hidden in new SDKs.
    private static func image(_ w: NSWindow) -> CGImage? {
        guard let p = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else { return nil }
        return unsafeBitCast(p, to: ListImage.self)(.null, 1 << 3, UInt32(w.windowNumber), 1)?.takeRetainedValue() // just this window, no shadow
    }

    /// The window, with its sheet or alert drawn on top.
    private static func capture(_ win: NSWindow, to url: URL) -> Bool {
        guard let base = image(win),
              let ctx = CGContext(data: nil, width: base.width, height: base.height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
        ctx.draw(base, in: CGRect(x: 0, y: 0, width: base.width, height: base.height))
        let k = CGFloat(base.width) / win.frame.width
        var top = win.attachedSheet
        while let s = top {
            if let im = image(s) {
                ctx.setShadow(offset: CGSize(width: 0, height: -10 * k), blur: 30 * k, color: CGColor(gray: 0, alpha: 0.45))
                ctx.draw(im, in: CGRect(x: (s.frame.minX - win.frame.minX) * k, y: (s.frame.minY - win.frame.minY) * k, width: s.frame.width * k, height: s.frame.height * k))
            }
            top = s.attachedSheet
        }
        guard let flat = ctx.makeImage(), let out = finish(flat), let png = NSBitmapImageRep(cgImage: out).representation(using: .png, properties: [:]) else { return false }
        return (try? png.write(to: url)) != nil
    }
}
