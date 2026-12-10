import Foundation
import Observation
import Y2MTP

@Observable
final class Syncer {
    struct Line: Identifiable { let id = UUID(); let ok: Bool?; let text: String }

    var running = false
    var finished = false
    var cancelRequested = false
    var bytesDone: Int64 = 0
    var bytesTotal: Int64 = 0
    var current = ""
    var log: [Line] = []
    var sent = 0
    var skipped = 0
    var failed = 0
    var verify = true

    /// Only touched on the device queue.
    @ObservationIgnored private var qDone: Int64 = 0
    @ObservationIgnored private var qSent = 0
    @ObservationIgnored private var qSkipped = 0
    @ObservationIgnored private var qFailed = 0

    var fraction: Double { bytesTotal > 0 ? min(1, Double(bytesDone) / Double(bytesTotal)) : 0 }

    static let ffmpeg: String? = ["/opt/homebrew/bin/ffmpeg", "/usr/local/bin/ffmpeg"].first { FileManager.default.isExecutableFile(atPath: $0) }

    func reset() {
        guard !running else { return }
        finished = false; log = []; bytesDone = 0; bytesTotal = 0; current = ""; sent = 0; skipped = 0; failed = 0
    }

    func run(albums: [Album], device: Device, done: @escaping () -> Void) {
        running = true; finished = false; cancelRequested = false
        bytesDone = 0; qDone = 0; bytesTotal = albums.reduce(0) { $0 + $1.size }
        log = []; sent = 0; skipped = 0; failed = 0; qSent = 0; qSkipped = 0; qFailed = 0
        let verify = self.verify
        device.queue.async { [self] in
            defer {
                y2_close()
                DispatchQueue.main.async { self.running = false; self.finished = true; device.connect(); done() }
            }
            Device.freeFromPTPCamera()
            var info = y2_info()
            guard y2_open(&info) == Y2_OK else { say(false, "Could not open the player: \(String(cString: y2_last_error()))"); return }
            let need = bytesTotal + 200 * 1024 * 1024
            guard Int64(info.free_bytes) > need else {
                say(false, "Not enough room on the SD card: need \(fmt(need)), free \(fmt(Int64(info.free_bytes)))."); return
            }
            let staging = FileManager.default.temporaryDirectory.appendingPathComponent("Y2Sync-\(UUID().uuidString)")
            try? FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: staging) }

            for album in albums {
                if cancelRequested { say(nil, "Stopped. Nothing half-sent is left on the player."); break }
                syncAlbum(album, staging: staging, verify: verify)
            }
            say(nil, "Done: \(qSent) sent, \(qSkipped) already there, \(qFailed) failed.")
        }
    }

    private func syncAlbum(_ a: Album, staging: URL, verify: Bool) {
        let path = "Music/\(a.destinationFolder)"
        var folderID: UInt32 = 0
        guard y2_ensure_folder(path, &folderID) == Y2_OK else {
            say(false, "\(a.title): \(String(cString: y2_last_error()))")
            count(failed: a.tracks.count); addBytes(a.size); return
        }
        say(nil, "▸ \(a.artist) — \(a.title)  →  \(path)")

        for t in a.tracks {
            if cancelRequested { return }
            let name = sanitize(t.fileName)
            var file = t.url
            var staged: URL?
            let changes = t.enabledChanges
            if !changes.isEmpty {
                do { staged = try stage(t, changes: changes, in: staging); file = staged! }
                catch { say(false, "\(name): \(error.localizedDescription) (skipped)"); count(failed: 1); addBytes(t.size); continue }
            }
            upload(file, to: folderID, name: name, size: t.size, verify: verify)
            if let s = staged { try? FileManager.default.removeItem(at: s) }
        }
        if let art = a.artFile {
            let name = "cover." + art.pathExtension.lowercased()
            upload(art, to: folderID, name: name, size: fileSize(art) ?? 0, verify: verify)
        }
    }

    private func upload(_ file: URL, to folder: UInt32, name: String, size: Int64, verify: Bool) {
        DispatchQueue.main.async { self.current = name }
        let base = qDone
        var ctx = ProgressCtx(syncer: self, base: base)
        let rc = withUnsafeMutablePointer(to: &ctx) { p in
            y2_upload(file.path, folder, name, verify ? 1 : 0, { sent, _, c in
                let ctx = c!.assumingMemoryBound(to: ProgressCtx.self).pointee
                let v = ctx.base + Int64(sent)
                DispatchQueue.main.async { ctx.syncer.bytesDone = v }
                return 0
            }, p)
        }
        switch Int(rc) {
        case Y2_OK: count(sent: 1); say(true, name + (verify ? "  (checked)" : ""))
        case Y2_EXISTS: count(skipped: 1); say(nil, "\(name) already on the player, left alone")
        default: count(failed: 1); say(false, "\(name): \(String(cString: y2_last_error()))")
        }
        setBytes(base + size)
    }

    /// Copies the track to staging and writes the tag fixes there. The source file is never opened for writing.
    func stage(_ t: Track, changes: [Field: String], in dir: URL) throws -> URL {
        let dst = dir.appendingPathComponent(UUID().uuidString + "." + t.url.pathExtension)
        try FileManager.default.copyItem(at: t.url, to: dst)
        try TagIO.write(dst, changes)
        guard let back = TagIO.read(dst) else { throw SyncError("could not re-read the fixed copy") }
        for (f, v) in changes where back.joined(f) != v && !(f == .track && back.trackNumber == Int(v)) {
            throw SyncError("\(f.label) did not save as \"\(v)\"")
        }
        if !Syncer.sameAudio(t.url, dst) {
            throw SyncError("audio changed while fixing tags")
        }
        return dst
    }

    /// True when both files hold the same audio. If ffmpeg's checksums differ on an
    /// MP3, compares the raw bytes between the tags: an ID3v1 tag added after a
    /// cut-off last frame fools ffmpeg into counting it as audio.
    static func sameAudio(_ a: URL, _ b: URL) -> Bool {
        guard let x = audioMD5(a), let y = audioMD5(b) else { return true }
        if x == y { return true }
        guard a.pathExtension.lowercased() == "mp3", let m = mp3Body(a), let n = mp3Body(b) else { return false }
        return !m.isEmpty && m == n
    }

    private static func mp3Body(_ u: URL) -> Data? {
        guard let raw = try? Data(contentsOf: u) else { return nil }
        var d = raw[...]
        while d.count > 10, d.starts(with: Array("ID3".utf8)) {
            let h = Array(d.prefix(10))
            let size = h[6...9].reduce(0) { $0 << 7 | Int($1 & 0x7f) }
            d = d.dropFirst(10 + size + (h[5] & 0x10 != 0 ? 10 : 0))
        }
        if d.count > 128, d.suffix(128).starts(with: Array("TAG".utf8)) { d = d.dropLast(128) }
        return Data(d)
    }

    static func audioMD5(_ u: URL) -> String? {
        guard let ff = Syncer.ffmpeg else { return nil }
        let p = Process(); p.executableURL = URL(fileURLWithPath: ff)
        p.arguments = ["-v", "error", "-i", u.path, "-map", "0:a", "-c", "copy", "-f", "md5", "-"]
        let pipe = Pipe(); p.standardOutput = pipe; p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return p.terminationStatus == 0 ? String(data: data, encoding: .utf8) : nil
    }

    private func say(_ ok: Bool?, _ s: String) { DispatchQueue.main.async { self.log.append(Line(ok: ok, text: s)) } }
    private func count(sent a: Int = 0, skipped b: Int = 0, failed c: Int = 0) {
        qSent += a; qSkipped += b; qFailed += c
        let (x, y, z) = (qSent, qSkipped, qFailed)
        DispatchQueue.main.async { self.sent = x; self.skipped = y; self.failed = z }
    }
    private func addBytes(_ n: Int64) { setBytes(qDone + n) }
    private func setBytes(_ v: Int64) { qDone = v; DispatchQueue.main.async { self.bytesDone = v } }
}

private struct ProgressCtx { let syncer: Syncer; let base: Int64 }

func fmt(_ b: Int64) -> String { ByteCountFormatter.string(fromByteCount: b, countStyle: .file) }
