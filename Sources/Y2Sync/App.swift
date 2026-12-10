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
    func applicationWillTerminate(_ n: Notification) { DeviceLibrary.cleanUp() }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard AppModel.shared.job.running else { return .terminateNow }
        let a = NSAlert()
        a.messageText = "Still working on your Y2"
        a.informativeText = "\(AppModel.shared.job.title). Best to let it finish or press Stop first."
        a.addButton(withTitle: "Keep going"); a.addButton(withTitle: "Quit anyway")
        return a.runModal() == .alertFirstButtonReturn ? .terminateCancel : .terminateNow
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { true }
}

@Observable
final class AppModel {
    static let shared = AppModel()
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
    let job: Job
    let syncer: Syncer
    init() { let j = Job(); job = j; syncer = Syncer(job: j) }
    var search = ""
    enum Look: String, CaseIterable { case albums = "Albums", songs = "Songs" }
    var look = Look.albums
    /// No long job and no scan: buttons that touch files are allowed.
    var idle: Bool { !job.running && !scanning }

    enum Filter: String, CaseIterable { case all = "All", fixes = "To review", art = "No art", new = "Not on Y2", dupes = "Duplicates" }
    /// The filters that make sense for what is open.
    var filters: [Filter] { source == .device ? [.all, .fixes, .art, .dupes] : [.all, .fixes, .art, .new] }

    var shown: [Album] {
        let list: [Album] = switch filter {
        case .all: albums
        case .fixes: albums.filter { $0.pendingCount > 0 }
        case .art: albums.filter { !$0.hasArt }
        case .new: albums.filter { if case .same = $0.deviceMatch { !$0.allOnDevice } else { true } }
        case .dupes: albums.filter { !$0.copies.isEmpty || $0.tracks.contains(where: \.repeated) }
                .sorted { plain($0.title) < plain($1.title) } // copies side by side
        }
        let q = plain(search)
        guard !q.isEmpty else { return list }
        return list.filter { a in plain(a.title + a.artist).contains(q) || a.tracks.contains { plain($0.value(.title) + $0.value(.artist)).contains(q) } }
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
                for a in found where a.allOnDevice { a.include = false }
                self.scanning = false
            }
        }
    }

    // MARK: Save fixes to the user's files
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
        save(list)
    }

    func save(_ list: [Album]) {
        guard let root, !list.isEmpty, idle else { return }
        let onDevice = source == .device
        let todo = list.flatMap(\.tracks).filter { !$0.enabledChanges.isEmpty }
        let bytes = todo.reduce(Int64(0)) { $0 + (onDevice ? Int64($1.remote?.size ?? 0) * 3 : $1.size) }
        job.begin(onDevice ? "Saving to the Y2" : "Saving to your files", bytes: bytes, items: todo.count)
        (onDevice ? device.queue : DispatchQueue.global(qos: .userInitiated)).async { [self] in
            var r: Saver.Report
            if onDevice {
                var info = y2_info()
                if Link.open(&info) == Y2_OK {
                    r = DeviceLibrary.save(albums: list, job: job)
                    y2_close()
                } else {
                    r = Saver.Report(); r.failed = ["Could not open the player: " + Link.error]
                }
            } else {
                r = Saver.save(albums: list, root: root, job: job)
            }
            DispatchQueue.main.async {
                for a in list { a.reloadFromDisk() }
                if onDevice { Dupes.find(self.albums); self.device.connect() }
                self.job.finish()
                self.saveReport = r
            }
        }
    }

    // MARK: Delete from the Y2
    var confirmDelete: [Track] = []  // songs waiting for the user's OK
    var deleteReport: String?

    func doDelete() {
        let list = confirmDelete.compactMap(\.remote); confirmDelete = []
        guard !list.isEmpty, idle else { return }
        job.begin("Deleting from the Y2", bytes: Int64(list.count), items: list.count, showSpeed: false)
        device.queue.async { [self] in
            var gone = Set<String>(), failed: [String] = []
            var info = y2_info()
            if Link.open(&info) == Y2_OK {
                (gone, failed) = DeviceLibrary.delete(list, job: job)
                y2_close()
            } else { failed = ["Could not open the player: " + Link.error] }
            DispatchQueue.main.async {
                for a in self.albums { a.tracks.removeAll { $0.remote.map { gone.contains($0.path) } ?? false } }
                self.albums.removeAll { $0.tracks.isEmpty }
                if !self.albums.contains(where: { $0.id == self.selection }) { self.selection = nil }
                Dupes.find(self.albums)
                self.job.finish()
                self.device.connect()
                if !failed.isEmpty { self.deleteReport = "\(gone.count) deleted. Not deleted (\(failed.count)):\n" + failed.prefix(8).joined(separator: "\n") }
            }
        }
    }

    /// Reads the tags of everything on the Y2.
    func openDevice() {
        guard device.state == .ready, idle else { return }
        source = .device; root = DeviceLibrary.mirror; albums = []; selection = nil
        scanning = true; scanned = 0; scanTotal = 0; filter = .all
        device.queue.async {
            func stop(_ m: String) {
                y2_close()
                DispatchQueue.main.async { self.scanning = false; self.root = nil; self.source = .folder; self.device.state = .error(m) }
            }
            var info = y2_info()
            guard Link.open(&info) == Y2_OK else { return stop(Link.error) }
            let map: [String: Remote]
            do { map = try DeviceLibrary.build { i, n in DispatchQueue.main.async { self.scanned = i; self.scanTotal = n } } }
            catch { return stop(error.localizedDescription) }
            y2_close()
            let found = DeviceLibrary.albums(map)
            DispatchQueue.main.async {
                self.albums = found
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
        if args.count >= 2, args[1] == "--mtp-helper" { exit(y2_helper_main()) }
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
        if args.count >= 3, args[1] == "--sync" {
            // Adds a music folder to the Y2 from the command line. Never overwrites or deletes.
            let device = Device(), syncer = Syncer()
            device.connect()
            while device.state == .connecting { RunLoop.main.run(until: Date().addingTimeInterval(0.1)) }
            guard device.state == .ready else { print("not ready: \(device.state)"); return }
            let albums = Scanner.scan(URL(fileURLWithPath: args[2])) { _ in }
            device.match(albums)
            for a in albums { print("\(a.deviceMatch)  \(a.artist) - \(a.title)") }
            syncer.run(albums: albums.filter { !$0.allOnDevice }, device: device) {}
            while syncer.running { RunLoop.main.run(until: Date().addingTimeInterval(0.2)) }
            RunLoop.main.run(until: Date().addingTimeInterval(0.5))
            syncer.log.forEach { print($0.ok == false ? "FAIL" : "    ", $0.text) }
            return
        }
        if args.count >= 4, args[1] == "--push" {
            // Test mode: add one file to an SD folder (never overwrites).
            var info = y2_info()
            guard Link.open(&info) == Y2_OK else { print("open failed"); return }
            let rc = Link.retry { _ in y2_put(args[2], args[3], URL(fileURLWithPath: args[2]).lastPathComponent, 1, 0, nil, nil) }
            print("upload rc \(rc) \(rc == Y2_OK ? "" : Link.error)"); y2_close(); return
        }
        if args.count >= 3, args[1] == "--device-fix" {
            // Test mode: scan the Y2, apply every suggestion in albums under args[2], save them to the Y2.
            var info = y2_info()
            guard Link.open(&info) == Y2_OK else { print("open failed"); return }
            let map = try! DeviceLibrary.build { _, _ in }
            let albums = DeviceLibrary.albums(map).filter { $0.remoteFolder?.hasPrefix(args[2]) == true }
            albums.forEach { $0.applyChecked() }
            for a in albums { for t in a.tracks { print("  \(t.fileName): \(t.enabledChanges)") } }
            let r = DeviceLibrary.save(albums: albums, job: Job())
            print("saved \(r.saved), failed \(r.failed)"); y2_close(); return
        }
        if args.count >= 2, args[1] == "--device-dry-run" {
            // Test mode: scan, RECONNECT, then do every save step except writing to the Y2.
            var info = y2_info()
            guard Link.open(&info) == Y2_OK else { print("open failed"); return }
            let map = try! DeviceLibrary.build { _, _ in }
            y2_close()
            let albums = DeviceLibrary.albums(map)
            for a in albums { a.applyChecked() }
            let want = albums.reduce(0) { $0 + $1.tracks.filter { !$0.enabledChanges.isEmpty }.count }
            guard Link.open(&info) == Y2_OK else { print("reopen failed"); return }
            let r = DeviceLibrary.save(albums: albums, dryRun: true, job: Job())
            y2_close()
            print("dry run: \(want) songs need fixes, \(r.saved) ok, \(r.failed.count) failed"); r.failed.forEach { print("  \($0)") }
            return
        }
        if args.count >= 2, args[1] == "--device-scan" {
            // Test mode: read tags on the Y2 (read-only) and print suggestions.
            var info = y2_info()
            guard Link.open(&info) == Y2_OK else { print("open failed: \(String(cString: y2_last_error()))"); return }
            let t0 = Date()
            let map = try! DeviceLibrary.build { i, n in if i % 100 == 0 || i == n { print("  \(i)/\(n)") } }
            y2_close()
            let albums = DeviceLibrary.albums(map)
            print("files with tags: \(map.count), albums: \(albums.count), took \(Int(Date().timeIntervalSince(t0)))s")
            for a in albums {
                print("== \(a.artist) - \(a.title)  [\(a.tracks.count) tracks, art: \(a.hasArt)]  \(a.tracks.first.map { $0.tags.seconds } ?? 0)s")
                for c in a.copies { if let b = albums.first(where: { $0.id == c }) { print("   COPY: \(a.remoteFolder ?? "") <-> \(b.remoteFolder ?? "")") } }
                for t in a.tracks { for f in t.fixes { print("   \(t.fileName): \(f.field.label) '\(f.old)' -> '\(f.new)'") } }
                for t in a.tracks where t.repeated { print("   TWICE: \(t.fileName)") }
            }
            return
        }
        if args.count >= 3, args[1] == "--save" {
            // Test mode: apply every suggestion and save it into the files in args[2].
            let root = URL(fileURLWithPath: args[2])
            let albums = Scanner.scan(root, progress: { _ in })
            albums.forEach { $0.applyChecked() }
            let r = Saver.save(albums: albums, root: root, job: Job())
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
