import AppKit
import Observation
import Y2MTP

/// The places in the sidebar.
enum Page: String, Hashable, CaseIterable {
    case albums, artists, songs, add, fixes, info, duplicates

    static let library: [Page] = [.albums, .artists, .songs]
    static let tidy: [Page] = [.fixes, .info, .duplicates]

    var title: String {
        switch self {
        case .albums: "Albums"
        case .artists: "Artists"
        case .songs: "Songs"
        case .add: "Add Music"
        case .fixes: "Suggested Fixes"
        case .info: "Missing Info"
        case .duplicates: "Duplicates"
        }
    }
    var symbol: String {
        switch self {
        case .albums: "square.stack"
        case .artists: "music.mic"
        case .songs: "music.note"
        case .add: "plus.square.on.square"
        case .fixes: "wand.and.sparkles"
        case .info: "questionmark.square.dashed"
        case .duplicates: "doc.on.doc"
        }
    }
}

@Observable
final class AppModel {
    static let shared = AppModel()
    let device = Device()
    let job: Job
    let syncer: Syncer

    /// Albums on the Y2.
    var library: [Album] = []
    /// Albums in the Mac folder being looked at, to add to the Y2.
    var incoming: [Album] = []
    var incomingRoot: URL?

    var scanningLibrary = false
    var scanningFolder = false
    var scanned = 0
    var scanTotal = 0
    /// The Y2 should be read again as soon as it is ready.
    @ObservationIgnored private var needsLoad = true

    // MARK: Where the window is
    private(set) var page = Page.albums
    /// Albums opened on top of the page.
    var path: [Album.ID] = []
    var search = ""
    /// The artist picked on the Artists page, in lower case.
    var artist: String?

    // MARK: Pop-ups (all shown by ContentView)
    var editing: Album?
    var editingSong: Track?
    var reviewing: Album?      // suggested fixes of one album
    var showSync = false
    var problem: Problem?
    var confirmSave: SaveRequest?
    var confirmDelete: [Track] = []
    var confirmLookup: [Album] = []
    var showIncomingFixes = false
    /// A short line that fades away, such as "Saved 12 songs".
    private(set) var status: String?
    @ObservationIgnored private var statusTimer: Timer?

    struct Problem: Identifiable { let id = UUID(); let title: String; var note = ""; let lines: [String]; var backupDir: URL? }
    struct SaveRequest {
        let albums: [Album]
        /// Also apply the ticked suggestions.
        let apply: Bool
        var onDevice: Bool { albums.first?.remoteFolder != nil }
        var songs: Int {
            albums.reduce(0) { $0 + $1.tracks.filter { t in t.fixes.contains { $0.applied || (apply && $0.enabled) } }.count }
        }
        var covers: Int { albums.filter { $0.droppedArt != nil || (apply && $0.coverPending && $0.coverTicked) }.count }
    }

    private init() { let j = Job(); job = j; syncer = Syncer(job: j) }

    /// No long job and no scan: buttons that touch files are allowed.
    var idle: Bool { !job.running && !scanningLibrary && !scanningFolder }
    var canRefresh: Bool { idle && device.state == .ready }

    func go(_ p: Page) { path = []; search = ""; page = p }
    func open(_ a: Album) { path.append(a.id) }
    func owner(of t: Track) -> Album? { (library + incoming).first { $0.tracks.contains { $0.id == t.id } } }
    func album(_ id: Album.ID) -> Album? { library.first { $0.id == id } ?? incoming.first { $0.id == id } }

    func say(_ s: String) {
        status = s
        statusTimer?.invalidate()
        statusTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: false) { [weak self] _ in self?.status = nil }
    }

    // MARK: Lists for the pages
    /// Albums in `list` that fit the search box.
    func found(_ list: [Album]) -> [Album] {
        let q = plain(search)
        guard !q.isEmpty else { return list }
        return list.filter { a in plain(a.title + a.artist).contains(q) || a.tracks.contains { plain($0.value(.title) + $0.value(.artist)).contains(q) } }
    }
    /// The Y2's albums that a Tidy Up page is about.
    func tidy(_ p: Page) -> [Album] {
        switch p {
        case .fixes: library.filter { $0.pendingCount > 0 || $0.unsaved }
        case .info: library.filter { !$0.gaps.isEmpty || $0.droppedArt != nil } // a new cover stays until it is saved
        case .duplicates: library.filter { !$0.copies.isEmpty || $0.tracks.contains(where: \.repeated) }
            .sorted { plain($0.title) < plain($1.title) } // copies side by side
        default: library
        }
    }
    var chosen: [Album] { incoming.filter(\.include) }
    var chosenBytes: Int64 { chosen.reduce(0) { $0 + $1.size } }
    var chosenFit: Bool { device.state != .ready || chosenBytes <= device.freeBytes }

    // MARK: The Y2
    /// Call when the player's state, its file list or `idle` changes.
    func deviceChanged() {
        guard !Demo.on else { return }
        if device.state == .absent, idle {
            needsLoad = true
            if !library.isEmpty { library = []; path = [] }
        }
        if device.state == .ready, needsLoad, idle { loadLibrary() }
    }
    func musicFoldersChanged() {
        guard !Demo.on else { return }
        let before = Dictionary(uniqueKeysWithValues: incoming.map { ($0.id, $0.deviceMatch) })
        device.match(incoming)
        // Newly found on the player: untick so it is not sent twice.
        for a in incoming where a.deviceMatch != before[a.id] && a.allOnDevice { a.include = false }
    }
    func refresh() { if canRefresh { needsLoad = true; deviceChanged() } }

    /// Reads the tags of everything on the Y2. The old list stays up until the new one is in.
    private func loadLibrary() {
        guard device.state == .ready, idle else { return }
        needsLoad = false
        scanningLibrary = true; scanned = 0; scanTotal = 0
        device.queue.async { [self] in
            func stop(_ m: String) {
                y2_close()
                DispatchQueue.main.async { self.scanningLibrary = false; self.needsLoad = true; self.device.state = .error(m) }
            }
            var info = y2_info()
            guard Link.open(&info) == Y2_OK else { return stop(Link.error) }
            let map: [String: Remote]
            do { map = try DeviceLibrary.build { i, n in DispatchQueue.main.async { self.scanned = i; self.scanTotal = n } } }
            catch { return stop(error.localizedDescription) }
            y2_close()
            let found = DeviceLibrary.albums(map)
            DispatchQueue.main.async {
                self.keepEdits(from: self.library, in: found)
                let key = { (a: Album) in (a.remoteFolder ?? "") + "|" + a.tags }
                let moved = Dictionary(found.map { (key($0), $0.id) }, uniquingKeysWith: { a, _ in a })
                let old = self.library
                self.path = self.path.compactMap { id in old.first { $0.id == id }.map { moved[key($0)] } ?? id }
                self.library = found
                self.scanningLibrary = false
            }
        }
    }

    /// Carries edits that are not saved yet over to a fresh reading of the same songs.
    private func keepEdits(from old: [Album], in new: [Album]) {
        var edits: [String: [Fix]] = [:], art: [String: URL] = [:], found: [String: Album] = [:]
        for a in old {
            if let d = a.droppedArt, let f = a.remoteFolder { art[f + "|" + a.tags] = d }
            for t in a.tracks { if let p = t.remote?.path { edits[p] = t.fixes.filter { $0.applied || $0.online } } }
            if !a.foundCovers.isEmpty, let f = a.remoteFolder { found[f + "|" + a.tags] = a }
        }
        for a in new {
            if let f = a.remoteFolder, let d = art[f + "|" + a.tags] { a.droppedArt = d }
            if let f = a.remoteFolder, let o = found[f + "|" + a.tags] { a.foundCovers = o.foundCovers; a.coverPick = o.coverPick; a.coverTicked = o.coverTicked }
            for t in a.tracks {
                for e in edits[t.remote?.path ?? ""] ?? [] {
                    t.fixes.removeAll { $0.field == e.field }
                    if t.tags.joined(e.field) != e.new { t.fixes.append(e) }
                }
            }
        }
    }

    // MARK: Adding music from this Mac
    func choose() {
        guard idle, !Demo.on else { return }
        let p = NSOpenPanel()
        p.canChooseDirectories = true; p.canChooseFiles = false; p.prompt = "Choose"
        p.message = "Choose a folder of music to add to your Y2."
        if p.runModal() == .OK, let u = p.url { open(u) }
    }

    func open(_ url: URL) {
        guard idle, !Demo.on else { return }
        go(.add)
        incomingRoot = url; incoming = []; scanningFolder = true; scanned = 0
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            let found = Scanner.scan(url) { n in DispatchQueue.main.async { self.scanned = n } }
            DispatchQueue.main.async {
                self.device.match(found)
                for a in found where a.allOnDevice { a.include = false }
                self.incoming = found
                self.scanningFolder = false
            }
        }
    }
    /// Forgets the folder. Changes no files.
    func closeFolder() { if idle { path = []; incoming = []; incomingRoot = nil } }

    func askSync() { if idle, !chosen.isEmpty { syncer.reset(); showSync = true } }
    func startSync() {
        guard idle, !Demo.on, !chosen.isEmpty else { return }
        syncer.run(albums: chosen, device: device) { [self] in
            needsLoad = true
            guard !showSync else { return } // the sheet says how it went
            let s = syncer
            s.finished = false
            if s.failed == 0 { say("Added \(count(s.sent, "song")) to your Y2") }
            else { problem = Problem(title: "Some songs weren't added", note: "\(count(s.sent, "song")) added. These were not:", lines: s.log.filter { $0.ok == false }.map(\.text)) }
        }
    }

    // MARK: Looking up online
    /// Asks before the first lookup ever; later clicks go straight on.
    func askLookup(_ list: [Album]) {
        let list = list.filter(\.canLookUp)
        guard idle, !list.isEmpty else { return }
        if Demo.on || UserDefaults.standard.bool(forKey: "lookupOK") { lookUp(list) } else { confirmLookup = list }
    }
    func doLookup() {
        let list = confirmLookup; confirmLookup = []
        UserDefaults.standard.set(true, forKey: "lookupOK")
        lookUp(list)
    }
    /// Only makes suggestions; changes no files.
    private func lookUp(_ list: [Album]) {
        guard idle, !list.isEmpty else { return }
        job.begin("Looking up online", bytes: Int64(list.count), items: list.count, showSpeed: false)
        Task { @MainActor in
            var trouble: [String] = [], inARow = 0
            for a in list where !job.cancelRequested && inARow < 2 {
                job.name(a.title)
                do {
                    if Demo.on { try await Demo.lookUp(a) } else { try await Lookup.run(a, covers: list.count == 1 || !a.hasArt) }
                    inARow = 0
                } catch { inARow += 1; trouble.append("\(a.title): \(error.localizedDescription)") }
                job.add(1); job.itemDone()
            }
            job.finish()
            let hits = list.filter(\.hasOnlineFixes)
            if !trouble.isEmpty {
                problem = Problem(title: "Couldn't look up everything", note: hits.isEmpty ? "" : "Found suggestions for \(count(hits.count, "album")). These had trouble:", lines: trouble)
            } else if hits.isEmpty { say("Nothing new found online") }
            else if list.count == 1 { reviewing = hits[0] }
            else {
                if page == .info { go(.fixes) } else if page == .add, hits[0].remoteFolder == nil { showIncomingFixes = true }
                say("Found suggestions for \(count(hits.count, "album"))")
            }
        }
    }

    // MARK: Saving tags and covers
    func askSave(_ list: [Album], applying: Bool = false) {
        let r = SaveRequest(albums: list.filter { $0.unsaved || (applying && $0.checkedPendingCount > 0) }, apply: applying)
        if !r.albums.isEmpty { confirmSave = r }
    }
    func doSave() {
        guard let r = confirmSave else { return }
        confirmSave = nil
        guard idle, !Demo.on else { return }
        if r.apply { r.albums.forEach { $0.applyChecked() } }
        save(r.albums)
    }

    /// Writes applied fixes and new covers. All of `list` is on the Y2, or all of it on this Mac.
    func save(_ list: [Album]) {
        guard !Demo.on, let first = list.first, idle else { return }
        let onDevice = first.remoteFolder != nil
        guard onDevice || incomingRoot != nil else { return }
        let root = incomingRoot
        let todo = list.flatMap(\.tracks).filter { !$0.enabledChanges.isEmpty }
        let bytes = todo.reduce(Int64(0)) { $0 + (onDevice ? Int64($1.remote?.size ?? 0) * 3 : $1.size) }
        job.begin(onDevice ? "Saving to your Y2" : "Saving to your files", bytes: bytes, items: todo.count)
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
                r = Saver.save(albums: list, root: root!, job: job)
            }
            DispatchQueue.main.async {
                for a in list { a.reloadFromDisk() }
                if onDevice { Dupes.find(self.library); self.device.connect() }
                self.job.finish()
                self.report(r)
            }
        }
    }

    private func report(_ r: Saver.Report) {
        let songs = r.saved == 1 ? "1 song" : "\(r.saved) songs"
        let covers = r.art == 0 ? "" : r.art == 1 ? "1 cover" : "\(r.art) covers"
        let what = [r.saved > 0 || r.art == 0 ? songs : "", covers].filter { !$0.isEmpty }.joined(separator: " and ")
        if r.failed.isEmpty { return say("Saved \(what)") }
        problem = Problem(title: r.saved == 0 ? "Nothing was saved" : "Some songs weren't saved",
                          note: r.saved == 0 ? "" : "Saved \(what). These were left as they were:", lines: r.failed, backupDir: r.backupDir)
    }

    // MARK: Deleting from the Y2
    func askDelete(_ tracks: [Track]) { if idle { confirmDelete = tracks.filter { $0.remote != nil } } }
    func doDelete() {
        let list = confirmDelete.compactMap(\.remote); confirmDelete = []
        guard !list.isEmpty, idle, !Demo.on else { return }
        job.begin("Deleting from your Y2", bytes: Int64(list.count), items: list.count, showSpeed: false)
        device.queue.async { [self] in
            var gone = Set<String>(), failed: [String] = []
            var info = y2_info()
            if Link.open(&info) == Y2_OK {
                (gone, failed) = DeviceLibrary.delete(list, job: job)
                y2_close()
            } else { failed = ["Could not open the player: " + Link.error] }
            DispatchQueue.main.async {
                for a in self.library { a.tracks.removeAll { $0.remote.map { gone.contains($0.path) } ?? false } }
                self.library.removeAll { $0.tracks.isEmpty }
                self.path.removeAll { self.album($0) == nil }
                Dupes.find(self.library)
                self.job.finish()
                self.device.connect()
                if failed.isEmpty { self.say("Deleted \(gone.count == 1 ? "1 song" : "\(gone.count) songs")") }
                else { self.problem = Problem(title: "Some songs weren't deleted", note: "\(gone.count) deleted. These are still on the Y2:", lines: failed) }
            }
        }
    }
}

extension Album {
    /// Applied fixes or a new cover that are not in the files yet.
    var unsaved: Bool { appliedCount > 0 || droppedArt != nil }
    /// The album tag as it is in the files.
    var tags: String { tracks.first?.tags.first(.album) ?? "" }
    var seconds: Int { tracks.reduce(0) { $0 + $1.tags.seconds } }
}

/// "1 album", "3 albums"
func count(_ n: Int, _ word: String) -> String { "\(n.formatted()) \(word)\(n == 1 ? "" : word.hasSuffix("x") ? "es" : "s")" }
func clock(_ s: Int) -> String { String(format: "%d:%02d", s / 60, s % 60) }
