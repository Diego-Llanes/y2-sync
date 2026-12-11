import AppKit
import Y2MTP
import UniformTypeIdentifiers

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
        if args.count >= 3, args[1] == "--test-edit" {
            // Test mode: edit and save the first album in args[2] the way the window does. Use a throwaway folder.
            let m = AppModel.shared
            func wait() { RunLoop.main.run(until: Date().addingTimeInterval(0.3)); while !m.idle { RunLoop.main.run(until: Date().addingTimeInterval(0.1)) } }
            m.open(URL(fileURLWithPath: args[2])); wait()
            guard let a = m.incoming.first else { print("no albums"); return }
            for t in a.tracks { t.edit(.album, "Edited Album"); t.edit(.artist, "One;Two") }
            m.askSave([a]); print("asks first: \(m.confirmSave.map { "\($0.songs) songs, on Y2 \($0.onDevice)" } ?? "no")")
            m.doSave(); wait()
            print("status: \(m.status ?? "-"), problem: \(m.problem?.lines.joined(separator: "; ") ?? "none"), unsaved: \(a.unsaved)")
            for t in a.tracks { print(t.fileName, TagIO.read(t.url)?.joined(.album) ?? "?", TagIO.read(t.url)?.joined(.artist) ?? "?") }
            return
        }
        if args.count >= 3, args[1] == "--test-lookup-save" {
            // Test mode: look up and save every album in the folder args[2] the way the window does. Use a throwaway folder.
            let m = AppModel.shared
            func wait() { RunLoop.main.run(until: Date().addingTimeInterval(0.3)); while !m.idle { RunLoop.main.run(until: Date().addingTimeInterval(0.1)) } }
            m.open(URL(fileURLWithPath: args[2])); wait()
            for a in m.incoming { print("\(a.artist) - \(a.title): \(a.gaps)") }
            m.confirmLookup = m.incoming.filter(\.canLookUp); m.doLookup(); wait()
            m.askSave(m.incoming, applying: true); print("asks first: \(m.confirmSave.map { "\($0.songs) songs, \($0.covers) covers" } ?? "no")")
            m.doSave(); wait()
            print("status: \(m.status ?? "-"), problem: \(m.problem?.lines.joined(separator: "; ") ?? "none")")
            for a in m.incoming {
                print("now \(a.artist) - \(a.title): \(a.gaps) unsaved \(a.unsaved)")
                for t in a.tracks { let g = TagIO.read(t.url)!; print("  ", t.fileName, Field.allCases.map { "\($0.label)=\(g.joined($0))" }) }
            }
            return
        }
        if args.count >= 5, args[1] == "--test-lookup" {
            // Test mode: look up artist args[2], album args[3] with args[4] songs. Songs are nameless, so everything is suggested.
            let tracks = (1...(Int(args[4]) ?? 1)).map { n -> Track in
                var t = TagSet(); t.values = [.artist: [args[2]], .album: [args[3]], .track: ["\(n)"]]
                return Track(url: URL(fileURLWithPath: "/none/\(n).mp3"), size: 0, tags: t)
            }
            let a = Album(folder: URL(fileURLWithPath: "/none"), tracks: tracks)
            var done = false
            Task { @MainActor in
                do { try await Lookup.run(a, covers: true) } catch { print("error: \(error.localizedDescription)") }
                done = true
            }
            while !done { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
            print("gaps: \(a.gaps)\ncovers: \(a.foundCovers.map(\.data.count)) ticked \(a.coverTicked), note: \(a.lookupNote ?? "-")")
            for t in tracks { print(t.fileName, t.fixes.map { "\($0.enabled ? "[x]" : "[ ]") \($0.field.label)=\($0.new)" }, t.fixes.first?.reason ?? "") }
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
        // Otherwise AppKit takes our arguments for files to open, and shows no window.
        UserDefaults.standard.register(defaults: ["NSTreatUnknownArgumentsAsOpen": "NO"])
        Y2SyncApp.main()
    }
}
