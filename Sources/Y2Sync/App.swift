import SwiftUI
import AppKit
import Y2MTP
import UniformTypeIdentifiers

struct Y2SyncApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    var body: some Scene {
        WindowGroup("Y2 Sync") { ContentView() }
            .defaultSize(width: 1200, height: 780)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ n: Notification) {
        NSApp.setActivationPolicy(.regular)
        DeviceLibrary.sweep()
        NSApp.activate(ignoringOtherApps: true)
    }
    func applicationWillTerminate(_ n: Notification) { try? FileManager.default.removeItem(at: DeviceLibrary.cache) }
    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { true }
}

@Observable
final class AppModel {
    var root: URL?
    enum Source { case folder, device }
    var source = Source.folder
    var scanTotal = 0
    var albums: [Album] = []
    var scanning = false
    var scanned = 0
    var selection: Album.ID?
    var filter = Filter.all
    let device = Device()
    let syncer = Syncer()

    enum Filter: String, CaseIterable { case all = "All", fixes = "To review", art = "No art", new = "Not on Y2" }

    var shown: [Album] {
        switch filter {
        case .all: albums
        case .fixes: albums.filter { $0.pendingCount > 0 }
        case .art: albums.filter { !$0.hasArt }
        case .new: albums.filter { $0.deviceMatch == .none }
        }
    }
    var chosen: [Album] { albums.filter(\.include) }
    var chosenBytes: Int64 { chosen.reduce(0) { $0 + $1.size } }

    func open(_ url: URL) {
        source = .folder
        root = url; albums = []; selection = nil; scanning = true; scanned = 0
        DispatchQueue.global(qos: .userInitiated).async {
            let found = Scanner.scan(url) { n in DispatchQueue.main.async { self.scanned = n } }
            DispatchQueue.main.async {
                self.albums = found
                self.device.match(found)
                for a in found { if case .same = a.deviceMatch { a.include = false } }
                self.scanning = false
            }
        }
    }

    // MARK: Save fixes to the user's files
    var saving: String?            // current file while saving
    var confirmSave: [Album] = []  // albums waiting for the user's OK
    var saveReport: Saver.Report?

    var unsaved: [Album] { albums.filter { $0.appliedCount > 0 || $0.droppedArt != nil } }

    func askSave(_ list: [Album]) { confirmSave = list.filter { $0.appliedCount > 0 || $0.droppedArt != nil } }

    func saveMessage(files: Int, art: Int) -> String {
        let place = source == .device ? "on the Y2" : "in your files"
        var m = "This changes the tags of \(files) files \(place) (\(confirmSave.count) albums)\(art > 0 ? " and adds \(art) cover.jpg" : "")."
        m += source == .device
            ? "\n\nEach file is copied to this Mac, fixed and checked (audio unchanged), sent back as a new file and read back. Only then is the old file removed."
            : "\n\nTags are written to a copy and checked (audio unchanged) before it replaces the original."
        m += Saver.keepBackups ? "\n\nBackups: on. Originals are kept in Y2Sync/backups." : "\n\nBackups: off."
        return m
    }

    func doSave() {
        let list = confirmSave; confirmSave = []
        guard let root, !list.isEmpty else { return }
        saving = ""
        let onDevice = source == .device
        (onDevice ? device.queue : DispatchQueue.global(qos: .userInitiated)).async {
            var r: Saver.Report
            if onDevice {
                Device.freeFromPTPCamera()
                var info = y2_info()
                if y2_open(&info) == Y2_OK {
                    r = DeviceLibrary.save(albums: list) { f in DispatchQueue.main.async { self.saving = f } }
                    y2_close()
                } else {
                    r = Saver.Report(); r.failed = ["Could not open the player: " + String(cString: y2_last_error())]
                }
            } else {
                r = Saver.save(albums: list, root: root) { f in DispatchQueue.main.async { self.saving = f } }
            }
            DispatchQueue.main.async {
                for a in list { a.reloadFromDisk() }
                self.saving = nil
                if onDevice { self.device.connect() }
                self.saveReport = r
            }
        }
    }

    /// Reads the tags of everything on the Y2 so they can be fixed there.
    func openDevice() {
        guard device.state == .ready, !scanning else { return }
        source = .device; root = DeviceLibrary.mirror; albums = []; selection = nil
        scanning = true; scanned = 0; scanTotal = 0; filter = .all
        device.queue.async {
            Device.freeFromPTPCamera()
            var info = y2_info()
            guard y2_open(&info) == Y2_OK else {
                let m = String(cString: y2_last_error())
                DispatchQueue.main.async { self.scanning = false; self.root = nil; self.source = .folder; self.device.state = .error(m) }
                return
            }
            let map = DeviceLibrary.build { i, n in DispatchQueue.main.async { self.scanned = i; self.scanTotal = n } }
            y2_close()
            let found = Scanner.scan(DeviceLibrary.mirror) { _ in }
            for a in found {
                for t in a.tracks {
                    t.remote = map[DeviceLibrary.rel(t.url)]
                }
                a.tracks.removeAll { $0.remote == nil }
                a.include = false
            }
            DispatchQueue.main.async {
                self.albums = found.filter { !$0.tracks.isEmpty }
                self.scanning = false
            }
        }
    }

    func choose() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true; p.canChooseFiles = false; p.prompt = "Scan"
        p.message = "Pick a folder of music. Y2 Sync only reads it; your files are never changed."
        if p.runModal() == .OK, let u = p.url { open(u) }
    }
}

@main
enum Main {
    static func main() {
        let args = CommandLine.arguments
        if args.count >= 3, args[1] == "--scan" {
            // Test mode: print albums and suggested fixes, change nothing.
            for a in Scanner.scan(URL(fileURLWithPath: args[2]), progress: { _ in }) {
                print("== \(a.artist) - \(a.title)  [\(a.tracks.count) tracks, art: \(a.hasArt), dest: \(a.destinationFolder)]")
                for w in a.warnings { print("   ! \(w)") }
                for t in a.tracks { for f in t.fixes { print("   \(t.fileName): \(f.field.label) '\(f.old)' -> '\(f.new)'") } }
            }
            return
        }
        if args.count >= 4, args[1] == "--stage" {
            // Test mode: write fixes to copies in args[3]; sources untouched.
            let out = URL(fileURLWithPath: args[3]); let sy = Syncer()
            for a in Scanner.scan(URL(fileURLWithPath: args[2]), progress: { _ in }) {
                a.applyChecked()
                for t in a.tracks where !t.enabledChanges.isEmpty {
                    do { let u = try sy.stage(t, changes: t.enabledChanges, in: out); print("ok  \(t.fileName) -> \(u.lastPathComponent)") }
                    catch { print("ERR \(t.fileName): \(error.localizedDescription)") }
                }
            }
            return
        }
        if args.count >= 4, args[1] == "--push" {
            // Test mode: add one file to an SD folder (never overwrites).
            Device.freeFromPTPCamera(); var info = y2_info()
            guard y2_open(&info) == Y2_OK else { print("open failed"); return }
            var fid: UInt32 = 0
            let a = y2_ensure_folder(args[3], &fid)
            let b = y2_upload(args[2], fid, URL(fileURLWithPath: args[2]).lastPathComponent, 1, nil, nil)
            print("folder rc \(a), upload rc \(b)"); y2_close(); return
        }
        if args.count >= 3, args[1] == "--device-fix" {
            // Test mode: scan the Y2, apply every suggestion in albums under args[2], save them to the Y2.
            Device.freeFromPTPCamera(); var info = y2_info()
            guard y2_open(&info) == Y2_OK else { print("open failed"); return }
            let map = DeviceLibrary.build { _, _ in }
            let albums = Scanner.scan(DeviceLibrary.mirror) { _ in }.filter { a in
                a.tracks.forEach { t in t.remote = map[DeviceLibrary.rel(t.url)] }
                return a.remoteFolder?.hasPrefix(args[2]) == true
            }
            albums.forEach { $0.applyChecked() }
            for a in albums { for t in a.tracks { print("  \(t.fileName): \(t.enabledChanges)") } }
            let r = DeviceLibrary.save(albums: albums) { print("  saving \($0)") }
            print("saved \(r.saved), failed \(r.failed)"); y2_close(); return
        }
        if args.count >= 2, args[1] == "--device-dry-run" {
            // Test mode: scan, RECONNECT, then do every save step except writing to the Y2.
            Device.freeFromPTPCamera(); var info = y2_info()
            guard y2_open(&info) == Y2_OK else { print("open failed"); return }
            let map = DeviceLibrary.build { _, _ in }
            y2_close()
            let albums = Scanner.scan(DeviceLibrary.mirror) { _ in }
            for a in albums { for t in a.tracks { t.remote = map[DeviceLibrary.rel(t.url)] }; a.applyChecked() }
            let want = albums.reduce(0) { $0 + $1.tracks.filter { !$0.enabledChanges.isEmpty }.count }
            Device.freeFromPTPCamera()
            guard y2_open(&info) == Y2_OK else { print("reopen failed"); return }
            let r = DeviceLibrary.save(albums: albums, dryRun: true) { _ in }
            y2_close()
            try? FileManager.default.removeItem(at: DeviceLibrary.cache)
            print("dry run: \(want) songs need fixes, \(r.saved) ok, \(r.failed.count) failed"); r.failed.forEach { print("  \($0)") }
            return
        }
        if args.count >= 2, args[1] == "--device-scan" {
            // Test mode: read tags on the Y2 (read-only) and print suggestions.
            Device.freeFromPTPCamera()
            var info = y2_info()
            guard y2_open(&info) == Y2_OK else { print("open failed: \(String(cString: y2_last_error()))"); return }
            let t0 = Date()
            let map = DeviceLibrary.build { i, n in if i % 100 == 0 || i == n { print("  \(i)/\(n)") } }
            y2_close()
            let albums = Scanner.scan(DeviceLibrary.mirror) { _ in }
            print("files with tags: \(map.count), albums: \(albums.count), took \(Int(Date().timeIntervalSince(t0)))s")
            for a in albums {
                print("== \(a.artist) - \(a.title)  [\(a.tracks.count) tracks, art: \(a.hasArt)]  \(a.tracks.first.map { $0.tags.seconds } ?? 0)s")
                for w in a.warnings { print("   ! \(w)") }
                for t in a.tracks { for f in t.fixes { print("   \(t.fileName): \(f.field.label) '\(f.old)' -> '\(f.new)'") } }
            }
            return
        }
        if args.count >= 3, args[1] == "--save" {
            // Test mode: apply every suggestion and save it into the files in args[2].
            let root = URL(fileURLWithPath: args[2])
            let albums = Scanner.scan(root, progress: { _ in })
            albums.forEach { $0.applyChecked() }
            let r = Saver.save(albums: albums, root: root, progress: { _ in })
            print("saved \(r.saved), failed \(r.failed), backups \(r.backupDir?.path ?? "-")")
            return
        }
        if args.count >= 3, args[1] == "--test-artdrop" {
            // Test mode: feed fake drops of a file, image data and a web link.
            let file = URL(fileURLWithPath: args[2])
            let data = try! Data(contentsOf: file)
            var cases: [(String, NSItemProvider)] = [
                ("file", NSItemProvider(contentsOf: file)!),
                ("image data", NSItemProvider(item: data as NSData, typeIdentifier: UTType.jpeg.identifier)),
                ("data: link", NSItemProvider(object: URL(string: "data:image/jpeg;base64," + data.base64EncodedString())! as NSURL)),
                ("web page link", NSItemProvider(object: URL(string: "https://example.com/")! as NSURL)),
            ]
            if args.count >= 4 { cases.append(("web image link", NSItemProvider(object: URL(string: args[3])! as NSURL))) }
            for (name, p) in cases {
                let sem = DispatchSemaphore(value: 0)
                ArtDrop.handle([p]) { r in
                    switch r {
                    case .success(let u): print("ok   \(name): \(u.lastPathComponent) \(fileSize(u) ?? 0) bytes")
                    case .failure(let e): print("fail \(name): \(e.localizedDescription)")
                    }
                    sem.signal()
                }
                while sem.wait(timeout: .now()) == .timedOut { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
            }
            return
        }
        Y2SyncApp.main()
    }
}
