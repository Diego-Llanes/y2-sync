import AppKit
import UniformTypeIdentifiers

/// Turns whatever was dropped (a file, raw image data from a browser, or a web
/// link to an image) into a JPEG file Y2 Sync owns, ready to send as cover.jpg.
enum ArtDrop {
    static let types: [UTType] = [.fileURL, .image, .url]

    static var folder: URL {
        let u = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Y2Sync/art", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    /// Calls done on the main queue with the saved file, or an error message.
    static func handle(_ providers: [NSItemProvider], done: @escaping (Result<URL, Error>) -> Void) {
        let finish: (Result<URL, Error>) -> Void = { r in DispatchQueue.main.async { done(r) } }
        guard let p = providers.first else { return }

        // 1. A local file.
        if p.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            _ = p.loadObject(ofClass: URL.self) { url, _ in
                if let url, url.isFileURL, let d = try? Data(contentsOf: url) { finish(save(d)) }
                else { tryImage(p, finish) }
            }
            return
        }
        tryImage(p, finish)
    }

    // 2. Image data (browsers usually give this when dragging a picture).
    private static func tryImage(_ p: NSItemProvider, _ finish: @escaping (Result<URL, Error>) -> Void) {
        if p.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
            p.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
                if let data, NSImage(data: data) != nil { finish(save(data)) }
                else { tryLink(p, finish) }
            }
            return
        }
        tryLink(p, finish)
    }

    // 3. A web link: download it and keep it only if it is really an image.
    private static func tryLink(_ p: NSItemProvider, _ finish: @escaping (Result<URL, Error>) -> Void) {
        guard p.canLoadObject(ofClass: URL.self) else { finish(.failure(SyncError("That drop had no image in it."))); return }
        _ = p.loadObject(ofClass: URL.self) { url, _ in
            guard let url, let scheme = url.scheme?.lowercased() else { finish(.failure(SyncError("That drop had no image in it."))); return }
            if scheme == "data", let d = dataURL(url.absoluteString) { finish(save(d)); return }
            guard scheme == "https" || scheme == "http" else { finish(.failure(SyncError("That drop had no image in it."))); return }
            var req = URLRequest(url: url, timeoutInterval: 20)
            req.setValue("Mozilla/5.0 (Macintosh)", forHTTPHeaderField: "User-Agent")
            URLSession.shared.dataTask(with: req) { d, _, err in
                if let d, NSImage(data: d) != nil { finish(save(d)) }
                else { finish(.failure(SyncError(err?.localizedDescription ?? "That link is a web page, not an image. Try dragging the full-size picture, or save it first."))) }
            }.resume()
        }
    }

    private static func dataURL(_ s: String) -> Data? {
        guard let comma = s.firstIndex(of: ","), s[..<comma].contains(";base64") else { return nil }
        return Data(base64Encoded: String(s[s.index(after: comma)...]))
    }

    /// Re-encodes as JPEG, at most 1000 px a side (plenty for the Y2's screen).
    static func save(_ data: Data) -> Result<URL, Error> {
        guard let src = NSImage(data: data), let cg = src.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return .failure(SyncError("Could not read that image."))
        }
        let maxSide = 1000.0
        let scale = min(1, maxSide / Double(max(cg.width, cg.height)))
        let w = max(1, Int(Double(cg.width) * scale)), h = max(1, Int(Double(cg.height) * scale))
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
            return .failure(SyncError("Could not convert that image."))
        }
        ctx.setFillColor(.white); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.interpolationQuality = .high
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let out = ctx.makeImage(),
              let jpg = NSBitmapImageRep(cgImage: out).representation(using: .jpeg, properties: [.compressionFactor: 0.9]) else {
            return .failure(SyncError("Could not convert that image."))
        }
        let url = folder.appendingPathComponent(UUID().uuidString + ".jpg")
        do { try jpg.write(to: url); return .success(url) } catch { return .failure(error) }
    }
}

extension Album {
    func setDroppedArt(_ r: Result<URL, Error>) {
        switch r {
        case .success(let u):
            droppedArt = u; thumbnail = nil; artError = nil; loadThumbnail()
            warnings = Rules.warnings(self)
        case .failure(let e):
            artError = e.localizedDescription
        }
    }
}
