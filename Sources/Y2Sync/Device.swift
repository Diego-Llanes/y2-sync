import Foundation
import IOKit
import IOKit.usb
import Observation
import Y2MTP

/// Watches USB for the Y2 and runs all MTP work on one serial queue.
@Observable
final class Device {
    enum State: Equatable { case absent, plugged, connecting, ready, error(String) }

    var state: State = .absent
    var model = ""
    var freeBytes: Int64 = 0
    var totalBytes: Int64 = 0
    /// Folder names under SD:/Music and the file names in each.
    var musicFolders: [String: Set<String>] = [:]

    static let vendor = 0x0525, product = 0xa4aa
    let queue = DispatchQueue(label: "y2.mtp")
    private var timer: Timer?

    func start() {
        guard !Demo.on else { return }
        poll()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.poll() }
    }

    static func usbPresent() -> Bool {
        let match = IOServiceMatching("IOUSBHostDevice") as NSMutableDictionary
        match["idVendor"] = vendor
        match["idProduct"] = product
        var it: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, match, &it) == KERN_SUCCESS else { return false }
        defer { IOObjectRelease(it) }
        let s = IOIteratorNext(it)
        if s != 0 { IOObjectRelease(s); return true }
        return false
    }

    private func poll() {
        let present = Device.usbPresent()
        switch (present, state) {
        case (false, .absent): break
        case (false, _): state = .absent; musicFolders = [:]; queue.async { y2_close() }
        case (true, .absent): state = .plugged; connect()
        default: break
        }
    }

    /// macOS's camera helper grabs MTP devices; it restarts by itself later.
    static func freeFromPTPCamera() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/pkill")
        p.arguments = ["-9", "ptpcamerad"]
        try? p.run(); p.waitUntilExit()
        usleep(400_000)
    }

    func connect() {
        guard !Demo.on else { return }
        state = .connecting
        queue.async { [self] in
            var info = y2_info()
            guard Link.open(&info) == Y2_OK else {
                let msg = Link.error
                DispatchQueue.main.async { self.state = .error(msg) }
                return
            }
            var folders: [String: Set<String>] = [:]
            let rc = Link.retry { _ in
                folders = [:]
                return Device.walk("Music") { _, path, _, _ in
                    let p = String(path.dropFirst("Music/".count)) as NSString
                    let dir = p.deletingLastPathComponent
                    if !dir.isEmpty { folders[dir, default: []].insert(nameKey(p.lastPathComponent)) }
                }
            }
            y2_close() // let go between jobs so the player stays happy
            let msg = Link.error
            DispatchQueue.main.async {
                // No Music folder yet is fine; a failed listing is not.
                guard rc == Y2_OK || rc == Y2_NOT_FOUND else { self.state = .error(msg); return }
                self.model = withUnsafeBytes(of: info.model) { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) }
                self.freeBytes = Int64(info.free_bytes)
                self.totalBytes = Int64(info.total_bytes)
                self.musicFolders = folders
                self.state = .ready
            }
        }
    }

    /// Device queue, device open.
    static func walk(_ root: String, _ body: (UInt32, String, UInt64, Int64) -> Void) -> Int32 {
        typealias Body = (UInt32, String, UInt64, Int64) -> Void
        return withoutActuallyEscaping(body) { b in
            var box: Body = b
            return withUnsafeMutablePointer(to: &box) { ptr in
                y2_walk(root, { id, path, size, mtime, ctx in
                    ctx!.assumingMemoryBound(to: Body.self).pointee(id, String(cString: path!), size, mtime)
                }, ptr)
            }
        }
    }

    static func list(_ path: String, _ body: (String, Bool, UInt64) -> Void) -> Int32 {
        typealias Body = (String, Bool, UInt64) -> Void
        return withoutActuallyEscaping(body) { b in
            var box: Body = b
            return withUnsafeMutablePointer(to: &box) { ptr in
                y2_list(path, { name, folder, size, ctx in
                    ctx!.assumingMemoryBound(to: Body.self).pointee(String(cString: name!), folder != 0, size)
                }, ptr)
            }
        }
    }

    /// Hands `body` to C as a progress callback (done, total).
    static func withProgress(_ body: @escaping (UInt64, UInt64) -> Void, _ call: (y2_progress_cb, UnsafeMutableRawPointer) -> Int32) -> Int32 {
        typealias Body = (UInt64, UInt64) -> Void
        var box: Body = body
        return withUnsafeMutablePointer(to: &box) { ptr in
            call({ d, t, ctx in ctx!.assumingMemoryBound(to: Body.self).pointee(d, t) }, ptr)
        }
    }

    /// Marks albums already on the card. Goes by file names, so an album in a
    /// folder with another name is still found and not sent twice.
    func match(_ albums: [Album]) {
        let keys = musicFolders.keys.map { ($0, norm($0)) }
        for a in albums {
            let names = Set(a.tracks.map { nameKey(sanitize($0.fileName)) })
            func missing(_ f: String) -> Int { names.subtracting(musicFolders[f] ?? []).count }
            if let hit = musicFolders.keys.first(where: { nameKey($0) == nameKey(a.destinationFolder) }) {
                a.deviceMatch = .same(hit, missing: missing(hit)); continue
            }
            let t = norm(a.title)
            let best = musicFolders.keys.map { ($0, names.count - missing($0)) }.max { $0.1 < $1.1 }
            if let (f, n) = best, n > 0, Double(n) >= 0.8 * Double(names.count), names.count >= 3 || (t.count >= 3 && norm(f).contains(t)) {
                a.deviceMatch = .same(f, missing: names.count - n)
            } else if t.count >= 3, let hit = keys.first(where: { $0.1.contains(t) }) { a.deviceMatch = .maybe(hit.0) }
            else { a.deviceMatch = .none }
        }
    }

    private func norm(_ s: String) -> String { plain(s) }
}

/// Letters and digits only, no accents or case: for comparing titles.
func plain(_ s: String) -> String {
    s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        .unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(String.init).joined()
}
/// File names compare without case, and "é" may be one or two characters.
func nameKey(_ s: String) -> String { s.precomposedStringWithCanonicalMapping.lowercased() }
