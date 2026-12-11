import Foundation
import Observation
import Y2MTP

@Observable
final class Syncer {
    struct Line: Identifiable { let id = UUID(); let ok: Bool?; let text: String }

    var running = false
    var finished = false
    var log: [Line] = []
    var sent = 0
    var skipped = 0
    var failed = 0
    /// Read every file back after sending it (a setting, on by default).
    var verify: Bool { UserDefaults.standard.object(forKey: "verifySync") as? Bool ?? true }
    let job: Job
    init(job: Job = Job()) { self.job = job }

    /// Only touched on the device queue.
    @ObservationIgnored private var qSent = 0
    @ObservationIgnored private var qSkipped = 0
    @ObservationIgnored private var qFailed = 0

    static let ffmpeg: String? = ["/opt/homebrew/bin/ffmpeg", "/usr/local/bin/ffmpeg"].first { FileManager.default.isExecutableFile(atPath: $0) }

    func reset() {
        guard !running else { return }
        finished = false; log = []; sent = 0; skipped = 0; failed = 0
    }

    func run(albums: [Album], device: Device, done: @escaping () -> Void) {
        guard !Demo.on else { return }
        reset(); running = true
        qSent = 0; qSkipped = 0; qFailed = 0
        let verify = self.verify
        let bytes = albums.reduce(0) { $0 + $1.size }
        job.begin("Syncing to the Y2", bytes: bytes, items: albums.reduce(0) { $0 + $1.tracks.count })
        device.queue.async { [self] in
            defer {
                y2_close()
                DispatchQueue.main.async { self.job.finish(); self.running = false; self.finished = true; device.connect(); done() }
            }
            var info = y2_info()
            guard Link.open(&info) == Y2_OK else { say(false, "Could not open the player: \(Link.error)"); return }
            let need = bytes + 200 * 1024 * 1024
            guard Int64(info.free_bytes) > need else {
                say(false, "Not enough room on the SD card: need \(fmt(need)), free \(fmt(Int64(info.free_bytes)))."); return
            }
            let staging = FileManager.default.temporaryDirectory.appendingPathComponent("Y2Sync-\(UUID().uuidString)")
            try? FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: staging) }

            for album in albums where !job.cancelRequested { syncAlbum(album, staging: staging, verify: verify) }
            if job.cancelRequested { say(nil, "Stopped. Nothing half-sent is left on the player.") }
            say(nil, "Done: \(qSent) sent, \(qSkipped) already there, \(qFailed) failed.")
        }
    }

    private func syncAlbum(_ a: Album, staging: URL, verify: Bool) {
        let path = "Music/\(a.targetFolder)"
        say(nil, "▸ \(a.artist) — \(a.title)  →  \(path)")
        for t in a.tracks where !job.cancelRequested {
            let name = sanitize(t.fileName)
            job.item(name, bytes: t.size) { progress in
                var file = t.url
                defer { if file != t.url { try? FileManager.default.removeItem(at: file) } }
                let changes = t.enabledChanges
                if !changes.isEmpty {
                    do { file = try stage(t, changes: changes, in: staging) }
                    catch { say(false, "\(name): \(error.localizedDescription) (skipped)"); count(failed: 1); return }
                }
                upload(file, to: path, name: name, verify: verify, progress: progress)
            }
        }
        if !job.cancelRequested, let art = a.artFile {
            job.name("cover")
            upload(art, to: path, name: "cover." + art.pathExtension.lowercased(), verify: verify) { _ in }
            job.add(fileSize(art) ?? 0)
        }
    }

    private func upload(_ file: URL, to folder: String, name: String, verify: Bool, progress: @escaping (Double) -> Void) {
        var started = false  // set once bytes may have reached the player: from then on a same-name file is ours
        let rc = Link.retry { again in
            Device.withProgress({ d, t in started = true; progress(t > 0 ? Double(d) / Double(t) : 0) }) { cb, ctx in
                y2_put(file.path, folder, name, verify ? 1 : 0, again && started ? 1 : 0, cb, ctx)
            }
        }
        switch rc {
        case Y2_OK: count(sent: 1); say(true, name + (verify ? "  (checked)" : ""))
        case Y2_EXISTS: count(skipped: 1); say(nil, "\(name) already on the player, left alone")
        default: count(failed: 1); say(false, "\(name): \(Link.error)")
        }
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
        var x: String?, y: String?
        DispatchQueue.concurrentPerform(iterations: 2) { i in if i == 0 { x = audioMD5(a) } else { y = audioMD5(b) } }
        guard let x, let y else { return true }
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
}

func fmt(_ b: Int64) -> String { ByteCountFormatter.string(fromByteCount: b, countStyle: .file) }
