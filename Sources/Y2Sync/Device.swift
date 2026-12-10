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
        state = .connecting
        queue.async { [self] in
            var info = y2_info()
            var rc = Y2_OK
            for attempt in 0..<4 {
                Device.freeFromPTPCamera()
                rc = Int(y2_open(&info))
                if rc == Y2_OK { break }
                Thread.sleep(forTimeInterval: Double(attempt + 1))
            }
            guard rc == Y2_OK else {
                let msg = String(cString: y2_last_error())
                DispatchQueue.main.async { self.state = .error(msg) }
                return
            }
            let folders = Device.readMusic()
            y2_close() // let go between jobs so the player stays happy
            DispatchQueue.main.async {
                self.model = withUnsafeBytes(of: info.model) { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) }
                self.freeBytes = Int64(info.free_bytes)
                self.totalBytes = Int64(info.total_bytes)
                self.musicFolders = folders
                self.state = .ready
            }
        }
    }

    /// Runs on `queue` with the device open.
    static func readMusic() -> [String: Set<String>] {
        var top: [String] = []
        list("Music") { name, isFolder, _ in if isFolder { top.append(name) } }
        var out: [String: Set<String>] = [:]
        for f in top {
            var names = Set<String>()
            list("Music/\(f)") { name, _, _ in names.insert(name) }
            out[f] = names
        }
        return out
    }

    static func list(_ path: String, _ body: (String, Bool, UInt64) -> Void) {
        typealias Body = (String, Bool, UInt64) -> Void
        withoutActuallyEscaping(body) { b in
            var box: Body = b
            withUnsafeMutablePointer(to: &box) { ptr in
                _ = y2_list(path, { name, folder, size, ctx in
                    let f = ctx!.assumingMemoryBound(to: Body.self).pointee
                    f(String(cString: name!), folder != 0, size)
                }, ptr)
            }
        }
    }

    /// Marks albums that already look present on the card.
    func match(_ albums: [Album]) {
        let keys = musicFolders.keys.map { ($0, norm($0)) }
        for a in albums {
            if musicFolders[a.destinationFolder] != nil { a.deviceMatch = .same(a.destinationFolder); continue }
            let t = norm(a.title)
            if t.count >= 3, let hit = keys.first(where: { $0.1.contains(t) }) { a.deviceMatch = .maybe(hit.0) }
            else { a.deviceMatch = .none }
        }
    }

    private func norm(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(String.init).joined()
    }
}
