import Foundation
import Y2MTP

struct Remote: Hashable { var id: UInt32; let path: String; var size: UInt64 }

/// Reads the tags of every track on the Y2 without copying whole songs.
/// Each track becomes a "sparse" file in a local mirror: same size, but only
/// the tag bytes (and a little audio) are filled in; the rest takes no disk.
/// TagLib and the normal scanner then read the mirror like any folder.
enum DeviceLibrary {
    static var cache: URL { FileManager.default.temporaryDirectory.appendingPathComponent("Y2Sync-device-\(getpid())", isDirectory: true) }
    static var mirror: URL { cache.appendingPathComponent("SD Card", isDirectory: true) }
    /// "Music/A/b.mp3" for a file in the mirror (temp paths may carry /private).
    static func rel(_ u: URL) -> String {
        let base = mirror.resolvingSymlinksInPath().path + "/"
        let p = u.resolvingSymlinksInPath().path
        return p.hasPrefix(base) ? String(p.dropFirst(base.count)) : p
    }
    static var work: URL { cache.appendingPathComponent("work", isDirectory: true) }

    /// Removes temp folders left by copies of the app that are no longer running.
    static func sweep() {
        let tmp = FileManager.default.temporaryDirectory
        for name in (try? FileManager.default.contentsOfDirectory(atPath: tmp.path)) ?? [] where name.hasPrefix("Y2Sync-device-") {
            if let pid = Int32(name.dropFirst("Y2Sync-device-".count)), kill(pid, 0) != 0, errno == ESRCH {
                try? FileManager.default.removeItem(at: tmp.appendingPathComponent(name))
            }
        }
    }

    /// Runs on the device queue with the device open.
    static func build(progress: @escaping (Int, Int) -> Void) -> [String: Remote] {
        let fm = FileManager.default
        sweep()
        try? fm.removeItem(at: cache)
        try? fm.createDirectory(at: mirror, withIntermediateDirectories: true)
        try? fm.createDirectory(at: work, withIntermediateDirectories: true)

        var files: [Remote] = []
        walk("") { id, path, size in files.append(Remote(id: id, path: path, size: size)) }
        let wanted = files.filter { f in
            let ext = (f.path as NSString).pathExtension.lowercased()
            return Scanner.audioExts.contains(ext) || (Scanner.artExts.contains(ext) && f.size < 8 << 20)
        }
        var map: [String: Remote] = [:]
        for (i, f) in wanted.enumerated() {
            progress(i + 1, wanted.count)
            let local = mirror.appendingPathComponent(f.path)
            try? fm.createDirectory(at: local.deletingLastPathComponent(), withIntermediateDirectories: true)
            let ext = local.pathExtension.lowercased()
            if Scanner.artExts.contains(ext) {
                _ = y2_download(f.id, local.path)
                continue
            }
            if fill(f, into: local, ext: ext) { map[f.path] = f }
        }
        return map
    }

    static func walk(_ root: String, _ body: (UInt32, String, UInt64) -> Void) {
        typealias Body = (UInt32, String, UInt64) -> Void
        withoutActuallyEscaping(body) { b in
            var box: Body = b
            withUnsafeMutablePointer(to: &box) { ptr in
                _ = y2_walk(root, { id, path, size, ctx in
                    ctx!.assumingMemoryBound(to: Body.self).pointee(id, String(cString: path!), size)
                }, ptr)
            }
        }
    }

    static func read(_ id: UInt32, _ off: UInt64, _ len: Int) -> Data? {
        guard len > 0 else { return Data() }
        var buf = [UInt8](repeating: 0, count: len)
        var got: UInt32 = 0
        guard y2_read(id, off, UInt32(len), &buf, &got) == Y2_OK else { return nil }
        return Data(buf.prefix(Int(got)))
    }

    /// Byte ranges that hold the tags for each format.
    static func ranges(_ f: Remote, ext: String) -> [(UInt64, Int)] {
        let size = f.size
        func clamp(_ off: UInt64, _ len: Int) -> (UInt64, Int) { (off, Int(min(UInt64(len), size > off ? size - off : 0))) }
        let tail = clamp(size > 128 * 1024 ? size - 128 * 1024 : 0, 128 * 1024)
        switch ext {
        case "mp3":
            guard let h = read(f.id, 0, 10), h.count == 10, h.starts(with: Array("ID3".utf8)) else { return [clamp(0, 256 * 1024), tail] }
            let sz = (Int(h[6] & 0x7f) << 21) | (Int(h[7] & 0x7f) << 14) | (Int(h[8] & 0x7f) << 7) | Int(h[9] & 0x7f)
            return [clamp(0, 10 + sz + 64 * 1024), tail]
        case "flac":
            var off: UInt64 = 4
            for _ in 0..<128 {
                guard let b = read(f.id, off, 4), b.count == 4 else { break }
                let len = (UInt64(b[1]) << 16) | (UInt64(b[2]) << 8) | UInt64(b[3])
                off += 4 + len
                if b[0] & 0x80 != 0 { break }
            }
            return [clamp(0, Int(off) + 16 * 1024)]
        case "m4a", "mp4", "alac", "aac":
            var out: [(UInt64, Int)] = []
            var off: UInt64 = 0
            while off + 8 <= size, out.count < 64 {
                guard let b = read(f.id, off, 16), b.count >= 8 else { break }
                var len = UInt64(b[0]) << 24 | UInt64(b[1]) << 16 | UInt64(b[2]) << 8 | UInt64(b[3])
                let kind = String(decoding: b[4..<8], as: UTF8.self)
                if len == 1, b.count >= 16 { len = b[8..<16].reduce(0) { $0 << 8 | UInt64($1) } }
                else if len == 0 { len = size - off }
                if len < 8 { break }
                if kind == "mdat" { out.append(clamp(off, 64 * 1024)) }      // header + a little audio
                else { out.append(clamp(off, Int(min(len, 64 << 20)))) }    // moov, ftyp, free…
                off += len
            }
            return out.isEmpty ? [clamp(0, 1 << 20), tail] : out
        default:
            return [clamp(0, 1 << 20), tail]
        }
    }

    static func fill(_ f: Remote, into local: URL, ext: String) -> Bool {
        FileManager.default.createFile(atPath: local.path, contents: nil)
        guard let h = try? FileHandle(forWritingTo: local) else { return false }
        defer { try? h.close() }
        try? h.truncate(atOffset: f.size)  // sparse: costs no disk
        for (off, len) in ranges(f, ext: ext) where len > 0 {
            var done = 0
            while done < len {
                let n = min(4 << 20, len - done)
                guard let d = read(f.id, off + UInt64(done), n), !d.isEmpty else { return false }
                try? h.seek(toOffset: off + UInt64(done)); try? h.write(contentsOf: d)
                done += d.count
                if d.count < n { break }
            }
        }
        return true
    }

    // MARK: - Writing fixes back to the player

    /// Runs on the device queue with the device open.
    static func save(albums: [Album], dryRun: Bool = false, progress: @escaping (String) -> Void) -> Saver.Report {
        var r = Saver.Report()
        let fm = FileManager.default
        let backup: URL? = Saver.keepBackups ? Saver.newBackupDir() : nil
        r.backupDir = backup
        let log = Saver.newLog()
        for a in albums {
            for t in a.tracks where !t.enabledChanges.isEmpty {
                guard let rem = t.remote else { continue }
                progress(t.fileName)
                let changes = t.enabledChanges
                let orig = work.appendingPathComponent(UUID().uuidString + "." + t.url.pathExtension)
                let fixed = work.appendingPathComponent(UUID().uuidString + "." + t.url.pathExtension)
                defer { try? fm.removeItem(at: orig); try? fm.removeItem(at: fixed) }
                do {
                    // Ids from the scan are stale after a reconnect: look the file up again.
                    var id: UInt32 = 0, size: UInt64 = 0
                    guard y2_find(rem.path, &id, &size) == Y2_OK else { throw SyncError(String(cString: y2_last_error())) }
                    guard size == rem.size else { throw SyncError("it changed on the player since the scan; scan again") }
                    var copied = false
                    for attempt in 0..<3 where !copied {
                        if attempt > 0 { try? fm.removeItem(at: orig); Thread.sleep(forTimeInterval: Double(attempt)) }
                        copied = y2_download(id, orig.path) == Y2_OK && fileSize(orig) == Int64(size)
                        if !copied { NSLog("Y2Sync: copy try %d failed for %@", attempt + 1, rem.path) }
                    }
                    guard copied else {
                        throw SyncError("could not copy it off the player; nothing changed")
                    }
                    if let backup {
                        let b = backup.appendingPathComponent(rem.path)
                        try fm.createDirectory(at: b.deletingLastPathComponent(), withIntermediateDirectories: true)
                        try fm.copyItem(at: orig, to: b)
                    }
                    try fm.copyItem(at: orig, to: fixed)
                    try TagIO.write(fixed, changes)
                    guard let back = TagIO.read(fixed) else { throw SyncError("could not re-read the fixed copy; nothing changed") }
                    for (f, v) in changes where back.joined(f) != v && !(f == .track && back.trackNumber == Int(v)) {
                        throw SyncError("\(f.label) did not save; nothing changed")
                    }
                    if !Syncer.sameAudio(orig, fixed) { throw SyncError("audio would change; nothing changed") }
                    if dryRun { r.saved += 1; continue }
                    var newID: UInt32 = 0
                    let rc = Int(y2_replace(fixed.path, id, &newID))
                    guard rc == Y2_OK else { throw SyncError(String(cString: y2_last_error())) }
                    t.remote = Remote(id: newID, path: rem.path, size: UInt64(fileSize(fixed) ?? 0))
                    t.savedRemote = changes  // folded into tags in reloadFromDisk
                    r.saved += 1
                    let entry: [String: Any] = ["player_file": rem.path, "changes": Dictionary(uniqueKeysWithValues: changes.map { ($0.key.rawValue, $0.value) }),
                                                "old": Dictionary(uniqueKeysWithValues: changes.keys.map { ($0.rawValue, t.tags.joined($0)) })]
                    if let line = try? JSONSerialization.data(withJSONObject: entry, options: [.sortedKeys]) {
                        if let h = try? FileHandle(forWritingTo: log) { h.seekToEndOfFile(); h.write(line + Data("\n".utf8)); try? h.close() }
                        else { try? (line + Data("\n".utf8)).write(to: log) }
                    }
                } catch {
                    r.failed.append("\(t.fileName): \(error.localizedDescription)")
                }
            }
            if let art = a.droppedArt, let folder = a.remoteFolder {
                var fid: UInt32 = 0
                if y2_ensure_folder(folder, &fid) == Y2_OK, y2_upload(art.path, fid, "cover.jpg", 1, nil, nil) == Y2_OK {
                    try? fm.copyItem(at: art, to: a.folder.appendingPathComponent("cover.jpg"))
                    r.art += 1
                }
            }
        }
        return r
    }
}
