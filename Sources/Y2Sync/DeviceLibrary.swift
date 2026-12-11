import Foundation
import Y2MTP

/// A file on the Y2. `id` is only good in the connection that listed it.
struct Remote: Hashable { var id: UInt32; let path: String; var size: UInt64; var mtime: Int64 = 0 }

/// Reads the tags of every track on the Y2 without copying whole songs.
/// Each track becomes a "sparse" file in a local mirror: same size, but only
/// the tag bytes (and a little audio) are filled in; the rest takes no disk.
/// TagLib and the normal scanner then read the mirror like any folder.
enum DeviceLibrary {
    /// Kept between runs so the next scan only reads new or changed songs. A second
    /// copy of the app (or a Mac that cannot lock it) gets its own temp folder.
    static let cache: URL = {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("Y2Sync", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let fd = Darwin.open(dir.appendingPathComponent("lock").path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        if fd >= 0, flock(fd, LOCK_EX | LOCK_NB) == 0 { return dir }
        return FileManager.default.temporaryDirectory.appendingPathComponent("Y2Sync-device-\(getpid())", isDirectory: true)
    }()
    static func cleanUp() {
        let temp = cache.lastPathComponent.hasPrefix("Y2Sync-device-")
        try? FileManager.default.removeItem(at: temp ? cache : work)
    }
    private static var index: URL { cache.appendingPathComponent("index.json") }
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
    static func build(progress: @escaping (Int, Int) -> Void) throws -> [String: Remote] {
        let fm = FileManager.default
        sweep()
        try? fm.removeItem(at: work)
        try? fm.createDirectory(at: mirror, withIntermediateDirectories: true)
        try? fm.createDirectory(at: work, withIntermediateDirectories: true)

        var files = try listAll()
        // A swap cut off halfway leaves "song.flac.y2sync-tmp" and no "song.flac": finish it.
        let names = Set(files.map(\.path)), suffix = ".y2sync-tmp"
        let halves = names.filter { $0.hasSuffix(suffix) }.map { String($0.dropLast(suffix.count)) }.filter { !names.contains($0) }
        if !halves.isEmpty {
            for h in halves { _ = Link.retry { _ in y2_finish_swap(h) } }
            files = try listAll()
        }
        let wanted = files.filter { f in
            let ext = (f.path as NSString).pathExtension.lowercased()
            return Scanner.audioExts.contains(ext) || (Scanner.artExts.contains(ext) && f.size < 8 << 20)
        }
        let known = (try? JSONDecoder().decode([String: [Int64]].self, from: Data(contentsOf: index))) ?? [:]
        var fresh: [String: [Int64]] = [:]
        var map: [String: Remote] = [:]
        var ids = Dictionary(files.map { ($0.path, $0.id) }, uniquingKeysWith: { a, _ in a })
        for (i, f) in wanted.enumerated() {
            progress(i + 1, wanted.count)
            let local = mirror.appendingPathComponent(f.path)
            let stamp = [Int64(f.size), f.mtime]
            var ok = f.mtime != 0 && known[f.path] == stamp && fileSize(local) == Int64(f.size)
            if !ok {
                try? fm.createDirectory(at: local.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? fm.removeItem(at: local)
                let ext = local.pathExtension.lowercased()
                if Scanner.artExts.contains(ext) {
                    ok = Link.retry { _ in y2_download(f.path, f.size, local.path, nil, nil) } == Y2_OK
                } else {
                    for attempt in 0..<3 where !ok {
                        if attempt > 0 { // reading failed: reopen, and relist because ids change
                            var info = y2_info(); y2_close()
                            guard Link.open(&info) == Y2_OK else { throw SyncError(Link.error) }
                            ids = Dictionary(try listAll().map { ($0.path, $0.id) }, uniquingKeysWith: { a, _ in a })
                        }
                        guard let id = ids[f.path] else { break }
                        ok = fill(Remote(id: id, path: f.path, size: f.size), into: local, ext: ext)
                    }
                }
                if !ok { try? fm.removeItem(at: local) }
            }
            guard ok else { continue }
            fresh[f.path] = stamp
            if Scanner.audioExts.contains(local.pathExtension.lowercased()) { map[f.path] = f }
        }
        // Forget what is no longer on the player.
        let keep = Set(fresh.keys.map(nameKey))
        if let e = fm.enumerator(at: mirror, includingPropertiesForKeys: [.isRegularFileKey]) {
            for case let u as URL in e where (try? u.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true && !keep.contains(nameKey(rel(u))) {
                try? fm.removeItem(at: u)
            }
        }
        try? JSONEncoder().encode(fresh).write(to: index, options: .atomic)
        return map
    }

    /// Albums from the mirror, tied to the files on the Y2.
    static func albums(_ map: [String: Remote]) -> [Album] {
        let byKey = Dictionary(map.map { (nameKey($0.key), $0.value) }, uniquingKeysWith: { a, _ in a })
        let found = Scanner.scan(mirror) { _ in }
        for a in found {
            for t in a.tracks { t.remote = byKey[nameKey(rel(t.url))] }
            a.tracks.removeAll { $0.remote == nil }
            a.include = false
        }
        let out = found.filter { !$0.tracks.isEmpty }
        Dupes.find(out)
        return out
    }

    private static func listAll() throws -> [Remote] {
        var files: [Remote] = []
        let rc = Link.retry { _ in
            files = []
            return Device.walk("") { id, path, size, mtime in files.append(Remote(id: id, path: path, size: size, mtime: mtime)) }
        }
        guard rc == Y2_OK else { throw SyncError(Link.error) }
        return files
    }

    static func read(_ id: UInt32, _ off: UInt64, _ len: Int) -> Data? {
        guard len > 0 else { return Data() }
        var buf = [UInt8](repeating: 0, count: len)
        var got: UInt32 = 0
        guard Int(y2_read(id, off, UInt32(len), &buf, &got)) == Y2_OK else { return nil }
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
        guard read(f.id, 0, 4) != nil else { return false }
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
    static func save(albums: [Album], dryRun: Bool = false, job: Job) -> Saver.Report {
        var r = Saver.Report()
        try? FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        let backup: URL? = Saver.keepBackups ? Saver.newBackupDir() : nil
        r.backupDir = backup
        let log = Saver.newLog()
        var dead = false
        for a in albums {
            for t in a.tracks where !t.enabledChanges.isEmpty && !job.cancelRequested && !dead {
                guard let rem = t.remote else { continue }
                job.item(t.fileName, bytes: Int64(rem.size) * 3) { progress in
                    do { try saveTrack(t, rem, backup: backup, log: log, dryRun: dryRun, progress: progress); r.saved += 1 }
                    catch { r.failed.append("\(t.fileName): \(error.localizedDescription)") }
                }
                // The player is really gone: stop here instead of failing every song that is left.
                if !Device.usbPresent() { dead = true; r.failed.append("The Y2 was unplugged, so the rest was not tried. Plug it in and save again.") }
            }
            if let art = a.droppedArt, let folder = a.remoteFolder, !dead, !job.cancelRequested {
                var started = false
                let rc = Link.retry { again in
                    Device.withProgress({ _, _ in started = true }) { cb, ctx in y2_put(art.path, folder, "cover.jpg", 1, again && started ? 1 : 0, cb, ctx) }
                }
                if rc == Y2_OK {
                    let mine = a.folder.appendingPathComponent("cover.jpg") // this Mac's copy
                    try? FileManager.default.removeItem(at: mine)
                    try? FileManager.default.copyItem(at: art, to: mine)
                    r.art += 1
                } else { r.failed.append("Cover for \(a.title): \(Link.error)") }
            }
        }
        return r
    }

    /// Copy off (1/3 of the progress), fix and check here, send and read back (2/3).
    private static func saveTrack(_ t: Track, _ rem: Remote, backup: URL?, log: URL, dryRun: Bool, progress: @escaping (Double) -> Void) throws {
        let fm = FileManager.default
        let changes = t.enabledChanges
        let orig = work.appendingPathComponent(UUID().uuidString + "." + t.url.pathExtension)
        let fixed = work.appendingPathComponent(UUID().uuidString + "." + t.url.pathExtension)
        defer { try? fm.removeItem(at: orig); try? fm.removeItem(at: fixed) }
        func part(_ from: Double, _ size: Double) -> (UInt64, UInt64) -> Void {
            { d, total in progress(from + size * Double(d) / Double(max(total, 1))) }
        }
        var rc = Link.retry { _ in
            try? fm.removeItem(at: orig)
            return Device.withProgress(part(0, 1.0 / 3)) { cb, ctx in y2_download(rem.path, rem.size, orig.path, cb, ctx) }
        }
        guard rc == Y2_OK else { throw SyncError(Link.error) }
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
        if dryRun { return }
        rc = Link.retry { again in
            Device.withProgress(part(1.0 / 3, 2.0 / 3)) { cb, ctx in y2_replace(fixed.path, rem.path, rem.size, again ? 1 : 0, cb, ctx) }
        }
        guard rc == Y2_OK else { throw SyncError(Link.error) }
        t.remote = Remote(id: 0, path: rem.path, size: UInt64(fileSize(fixed) ?? 0))
        t.savedRemote = changes  // folded into tags in reloadFromDisk
        Saver.append(["player_file": rem.path, "changes": Dictionary(uniqueKeysWithValues: changes.map { ($0.key.rawValue, $0.value) }),
                      "old": Dictionary(uniqueKeysWithValues: changes.keys.map { ($0.rawValue, t.tags.joined($0)) })], to: log)
    }

    // MARK: - Deleting

    static let sidecarExts: Set<String> = ["jpg", "jpeg", "png", "webp", "lrc", "txt", "nfo", "cue", "m3u", "m3u8", "log", "sfv", "md5", "ini", "db", "url"]

    /// Deletes songs from the Y2. A folder left with no songs loses its covers and goes too.
    /// Returns the paths that are gone. Device queue, device open.
    static func delete(_ tracks: [Remote], job: Job) -> (gone: Set<String>, failed: [String]) {
        var gone = Set<String>(), failed: [String] = []
        let log = Saver.newLog()
        for f in tracks where !job.cancelRequested {
            let name = (f.path as NSString).lastPathComponent
            job.item(name, bytes: 1) { _ in
                let rc = remove(f.path, f.size)
                if rc == Y2_OK { gone.insert(f.path); Saver.append(["deleted": f.path, "size": f.size], to: log) }
                else { failed.append("\(name): \(Link.error)") }
            }
        }
        for dir in Set(gone.map { ($0 as NSString).deletingLastPathComponent }) where dir.contains("/") {
            var rest: [(String, UInt64)] = [], onlySidecars = true
            let rc = Link.retry { _ in
                rest = []; onlySidecars = true
                return Device.list(dir) { name, isFolder, size in
                    if isFolder || !(name.hasPrefix("._") || sidecarExts.contains((name as NSString).pathExtension.lowercased())) { onlySidecars = false }
                    rest.append((name, size))
                }
            }
            guard rc == Y2_OK, onlySidecars else { continue }
            for (name, size) in rest where remove("\(dir)/\(name)", size) == Y2_OK { Saver.append(["deleted": "\(dir)/\(name)", "size": size], to: log) }
            _ = Link.retry { _ in y2_delete_empty_folder(dir) }
        }
        return (gone, failed)
    }

    /// After a dropped link "not there" means the first try worked.
    private static func remove(_ path: String, _ size: UInt64) -> Int {
        var retried = false
        let rc = Link.retry { again in retried = again; return y2_delete(path, size) }
        return retried && rc == Y2_NOT_FOUND ? Y2_OK : rc
    }
}
