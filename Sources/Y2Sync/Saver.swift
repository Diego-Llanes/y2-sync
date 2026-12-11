import Foundation
import CryptoKit

/// Writes applied fixes into the user's own files, safely:
/// 1. if backups are on, copy the original to a backup folder and check the copy,
/// 2. write the tags to a temp copy beside the original,
/// 3. check the new tags and that the audio is unchanged,
/// 4. swap the temp copy in (atomic replace).
/// If any step fails, the original is left as it was.
enum Saver {
    struct Report { var saved = 0; var failed: [String] = []; var art = 0; var backupDir: URL? }

    /// Off unless the user turns it on (backups can be large).
    static var keepBackups: Bool { UserDefaults.standard.bool(forKey: "keepBackups") }

    /// Small text log of every change, kept even without backups.
    static func newLog() -> URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Y2Sync/logs", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        return dir.appendingPathComponent(f.string(from: Date()) + ".jsonl")
    }

    static var backupsRoot: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Y2Sync/backups", isDirectory: true)
    }

    static func newBackupDir() -> URL {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        let u = backupsRoot.appendingPathComponent(f.string(from: Date()), isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    /// Runs off the main thread. `root` is the scanned folder (for backup paths).
    static func save(albums: [Album], root: URL, job: Job) -> Report {
        var r = Report()
        let backup: URL? = keepBackups ? newBackupDir() : nil
        r.backupDir = backup
        let log = newLog()
        let todo = albums.flatMap(\.tracks).filter { !$0.enabledChanges.isEmpty }
        let lock = NSLock()
        let pool = OperationQueue()
        pool.maxConcurrentOperationCount = 4
        for t in todo {
            pool.addOperation {
                if job.cancelRequested { return }
                job.item(t.fileName, bytes: t.size) { _ in
                    do {
                        try saveTrack(t, changes: t.enabledChanges, root: root, backup: backup, log: log, lock: lock)
                        lock.withLock { r.saved += 1 }
                    } catch {
                        lock.withLock { r.failed.append("\(t.fileName): \(error.localizedDescription)") }
                    }
                }
            }
        }
        pool.waitUntilAllOperationsAreFinished()
        for a in albums { if let art = a.droppedArt { if (try? saveArt(art, to: a.folder)) != nil { r.art += 1 } } }
        return r
    }

    static func saveTrack(_ t: Track, changes: [Field: String], root: URL, backup: URL?, log: URL, lock: NSLock) throws {
        let fm = FileManager.default
        let src = t.url
        // Same file as when scanned? If not, someone changed it; do not guess.
        guard let now = TagIO.read(src), now == t.tags else { throw SyncError("file changed since the scan; rescan first") }

        // 1. Backup (if on), checked byte for byte.
        var origHash = ""
        var bak: URL?
        if let backup {
            origHash = try sha256(src)
            let rel = src.path.hasPrefix(root.path + "/") ? String(src.path.dropFirst(root.path.count + 1)) : src.lastPathComponent
            let b = backup.appendingPathComponent(rel)
            try fm.createDirectory(at: b.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.copyItem(at: src, to: b)
            guard try sha256(b) == origHash else { throw SyncError("backup copy did not match; nothing changed") }
            bak = b
        }

        // 2. Temp copy beside the original (same disk, so the swap is atomic).
        let tmp = src.deletingLastPathComponent().appendingPathComponent(".y2sync-\(UUID().uuidString).\(src.pathExtension)")
        defer { try? fm.removeItem(at: tmp) }
        try fm.copyItem(at: src, to: tmp)
        try TagIO.write(tmp, changes)

        // 3. Check tags and audio.
        guard let back = TagIO.read(tmp) else { throw SyncError("could not re-read the fixed file; nothing changed") }
        for (f, v) in changes where back.joined(f) != v && !(f == .track && back.trackNumber == Int(v)) {
            throw SyncError("\(f.label) did not save; nothing changed")
        }
        if !Syncer.sameAudio(src, tmp) { throw SyncError("audio would change; nothing changed") }

        // 4. Swap in, keeping the original's dates.
        let attrs = try? fm.attributesOfItem(atPath: src.path)
        _ = try fm.replaceItemAt(src, withItemAt: tmp)
        if let d = attrs?[.creationDate] { try? fm.setAttributes([.creationDate: d], ofItemAtPath: src.path) }

        let entry: [String: Any] = [
            "file": src.path, "backup": bak?.path ?? "", "sha256_before": origHash,
            "changes": Dictionary(uniqueKeysWithValues: changes.map { ($0.key.rawValue, $0.value) }),
            "old": Dictionary(uniqueKeysWithValues: changes.keys.map { ($0.rawValue, t.tags.joined($0)) }),
        ]
        lock.withLock { append(entry, to: log) }
    }

    static func append(_ entry: [String: Any], to log: URL) {
        guard let line = try? JSONSerialization.data(withJSONObject: entry, options: [.sortedKeys]) else { return }
        if let h = try? FileHandle(forWritingTo: log) { h.seekToEndOfFile(); h.write(line + Data("\n".utf8)); try? h.close() }
        else { try? (line + Data("\n".utf8)).write(to: log) }
    }

    /// Puts a dropped cover in the album folder as cover.jpg; never replaces an existing image.
    static func saveArt(_ art: URL, to folder: URL) throws -> URL {
        let dst = folder.appendingPathComponent("cover.jpg")
        guard !FileManager.default.fileExists(atPath: dst.path) else { throw SyncError("cover.jpg already exists") }
        try FileManager.default.copyItem(at: art, to: dst)
        return dst
    }

    static func sha256(_ u: URL) throws -> String {
        let h = FileHandle(forReadingAtPath: u.path)!
        defer { try? h.close() }
        var hasher = SHA256()
        while let d = try h.read(upToCount: 4 << 20), !d.isEmpty { hasher.update(data: d) }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

extension Album {
    /// After saving: re-read tags from disk and rebuild suggestions.
    func reloadFromDisk() {
        // Fixes that failed to save stay applied, so Save can be pressed again.
        let kept = tracks.map { $0.fixes.filter(\.applied) }
        for t in tracks {
            if t.remote != nil {
                for (f, v) in t.savedRemote { t.tags.values[f] = v.isEmpty ? nil : [v] }
                t.savedRemote = [:]
            } else if let fresh = TagIO.read(t.url) { t.tags = fresh }
            t.fixes = Rules.trackFixes(t)
        }
        Rules.albumArtistFixes(self)
        for (t, old) in zip(tracks, kept) {
            for i in t.fixes.indices where old.contains(where: { $0.field == t.fixes[i].field && $0.new == t.fixes[i].new }) { t.fixes[i].applied = true }
        }
        if droppedArt != nil, FileManager.default.fileExists(atPath: folder.appendingPathComponent("cover.jpg").path) {
            sidecarArt = folder.appendingPathComponent("cover.jpg"); droppedArt = nil; foundCovers = []
        }
        for (t, old) in zip(tracks, kept) {
            for f in old where (f.reason == Track.byHand || f.online) && t.tags.joined(f.field) != f.new {
                t.fixes.removeAll { $0.field == f.field }; t.fixes.append(f)
            }
        }
        warnings = Rules.warnings(self)
    }
}
