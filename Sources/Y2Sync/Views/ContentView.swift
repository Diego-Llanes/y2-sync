import SwiftUI
import AppKit

/// The window: sidebar, pages and every pop-up.
struct ContentView: View {
    @Bindable var model: AppModel
    @State private var dropHover = false

    var body: some View {
        NavigationSplitView {
            Sidebar(model: model).navigationSplitViewColumnWidth(min: 200, ideal: 220, max: 300)
        } detail: {
            NavigationStack(path: $model.path) {
                page
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .navigationTitle(model.page.title)
                    .navigationSubtitle(subtitle)
                    .navigationDestination(for: Album.ID.self) { id in
                        if let a = model.album(id) { AlbumPage(model: model, album: a) }
                        else { ContentUnavailableView("This album is gone", systemImage: "square.stack") }
                    }
            }
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    RefreshButton(model: model).help("Read the Y2 again")
                    AddButton(model: model).help("Add music from this Mac")
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar }
            .onDrop(of: [.fileURL], isTargeted: $dropHover) { providers in
                _ = providers.first?.loadObject(ofClass: URL.self) { url, _ in
                    if let url, url.hasDirectoryPath { DispatchQueue.main.async { model.open(url) } }
                }
                return true
            }
            .overlay {
                if dropHover {
                    RoundedRectangle(cornerRadius: Style.panel).strokeBorder(Color.accentColor, lineWidth: 3).padding(4).allowsHitTesting(false)
                }
            }
        }
        .searchable(text: $model.search, placement: .toolbar, prompt: "Search")
        .frame(minWidth: 820, minHeight: 520)
        .onAppear(perform: start)
        .onChange(of: model.device.musicFolders) { model.musicFoldersChanged() }
        .onChange(of: model.device.state) { model.deviceChanged() }
        .onChange(of: model.idle) { model.deviceChanged() }
        .sheet(isPresented: $model.showSync) { SyncSheet(model: model) }
        .sheet(item: $model.editing) { EditSheet(model: model, album: $0) }
        .sheet(item: $model.editingSong) { t in
            if let a = model.owner(of: t) { SongEditSheet(model: model, album: a, track: t) }
        }
        .sheet(item: $model.reviewing) { FixSheet(model: model, album: $0) }
        .sheet(item: $model.problem) { ProblemSheet(problem: $0) }
        .alert(saveTitle, isPresented: Binding(get: { model.confirmSave != nil }, set: { if !$0 { model.confirmSave = nil } })) {
            Button("Save") { model.doSave() }
            Button("Cancel", role: .cancel) { model.confirmSave = nil }
        } message: { Text(saveMessage) }
        .alert(deleteTitle, isPresented: Binding(get: { !model.confirmDelete.isEmpty }, set: { if !$0 { model.confirmDelete = [] } })) {
            Button("Delete", role: .destructive) { model.doDelete() }
            Button("Cancel", role: .cancel) { model.confirmDelete = [] }
        } message: { Text(deleteMessage) }
        .alert("Look up \(count(model.confirmLookup.count, "album")) online?", isPresented: Binding(get: { !model.confirmLookup.isEmpty }, set: { if !$0 { model.confirmLookup = [] } })) {
            Button("Look Up") { model.doLookup() }
            Button("Cancel", role: .cancel) { model.confirmLookup = [] }
        } message: { Text(Self.lookupMessage) }
    }

    static let lookupMessage = "This sends their artist and album names to MusicBrainz and the Cover Art Archive. Nothing changes until you save."

    @ViewBuilder var page: some View {
        switch model.page {
        case .add: AddMusicPage(model: model)
        case _ where model.library.isEmpty: NoLibrary(model: model)
        case .albums: AlbumsPage(model: model)
        case .artists: ArtistsPage(model: model)
        case .songs: SongsPage(model: model)
        case .fixes: FixesPage(model: model)
        case .info: MissingInfoPage(model: model)
        case .duplicates: DuplicatesPage(model: model)
        }
    }

    var subtitle: String {
        switch model.page {
        case .add:
            return model.incomingRoot?.lastPathComponent ?? ""
        case .albums, .artists, .songs:
            guard !model.library.isEmpty else { return "" }
            return "\(count(model.library.count, "album")), \(count(model.library.reduce(0) { $0 + $1.tracks.count }, "song"))"
        case .fixes, .info, .duplicates:
            return count(model.tidy(model.page).count, "album")
        }
    }

    @ViewBuilder var bottomBar: some View {
        Group {
            if model.job.running, !model.showSync { JobBar(job: model.job, show: model.syncer.running ? { model.showSync = true } : nil) }
            else if let s = model.status {
                Label(s, systemImage: "checkmark").font(.callout).padding(.horizontal, 16).padding(.vertical, 9).floating()
                    .transition(.opacity)
            }
        }
        .padding(.horizontal, Style.gap).padding(.bottom, 14)
        .animation(.default, value: model.status)
        .animation(.default, value: model.job.running)
    }

    func start() {
        if Demo.on { Demo.start(model) }
        Shots.start(model)
        if Demo.on { return }
        model.device.start()
        let a = CommandLine.arguments
        if let i = a.firstIndex(of: "--open"), i + 1 < a.count { model.open(URL(fileURLWithPath: a[i + 1])) }
    }

    // MARK: Words for the alerts
    var saveTitle: String {
        guard let r = model.confirmSave else { return "" }
        let what = [r.songs > 0 ? count(r.songs, "song") : "", r.covers > 0 ? count(r.covers, "cover") : ""].filter { !$0.isEmpty }.joined(separator: " and ")
        return "Save changes to \(what)?"
    }
    var saveMessage: String {
        guard let r = model.confirmSave else { return "" }
        return (r.onDevice ? "This changes the files on your Y2. Each song is checked before the old one is removed."
                : "This changes the files on this Mac. Each song is checked before it replaces the old one.")
            + (Saver.keepBackups ? " A backup of each is kept on this Mac." : "")
    }
    var deleteTitle: String {
        let n = model.confirmDelete
        return "Delete \(n.count == 1 ? "“\(n[0].value(.title).isEmpty ? n[0].fileName : n[0].value(.title))”" : "\(n.count) songs") from your Y2?"
    }
    /// Says exactly which files go.
    var deleteMessage: String {
        let list = model.confirmDelete
        let folders = Set(list.map { (($0.remote?.path ?? "") as NSString).deletingLastPathComponent }).sorted()
        let place = list.count == 1 ? (list[0].remote?.path ?? "")
            : folders.prefix(3).joined(separator: "\n") + (folders.count > 3 ? "\nand \(folders.count - 3) more folders" : "")
        return place + "\n\nThis frees \(fmt(list.reduce(0) { $0 + Int64($1.remote?.size ?? 0) })). A folder left with no songs is removed too, with its cover and lyrics. This can't be undone."
    }
}

// Toolbars and menus only notice changes to the model inside views of their own.
struct RefreshButton: View {
    let model: AppModel
    var title = "Refresh"
    var body: some View {
        Button { model.refresh() } label: { Label(title, systemImage: "arrow.clockwise") }.disabled(!model.canRefresh)
    }
}
struct AddButton: View {
    let model: AppModel
    var title = "Add Music"
    var body: some View {
        Button { model.choose() } label: { Label(title, systemImage: "plus") }.disabled(!model.idle)
    }
}

/// Shown when there is nothing from the Y2 to look at.
struct NoLibrary: View {
    let model: AppModel
    var body: some View {
        switch model.device.state {
        case .absent:
            ContentUnavailableView("Connect Your Y2", systemImage: "ipod", description: Text("Plug it in with a USB cable to see your music."))
        case .error(let m):
            ContentUnavailableView { Label("Can't Read Your Y2", systemImage: "exclamationmark.triangle") }
                description: { Text(m) } actions: { Button("Try Again") { model.device.connect() } }
        case .plugged, .connecting:
            ProgressView("Connecting to your Y2…")
        case .ready where model.scanningLibrary:
            VStack(spacing: 10) {
                if model.scanTotal > 0 {
                    ProgressView(value: Double(model.scanned), total: Double(model.scanTotal)).frame(width: 280)
                    Text("Reading your music: \(model.scanned) of \(model.scanTotal)").monospacedDigit()
                } else { ProgressView(); Text("Finding your music…") }
                Text("This is slow only the first time.").font(.caption).foregroundStyle(.secondary)
            }
        case .ready:
            ContentUnavailableView { Label("No Music Yet", systemImage: "music.note") }
                description: { Text("Drop a folder of music here, or choose one.") }
                actions: { Button("Add Music…") { model.choose() }.buttonStyle(.borderedProminent).disabled(!model.idle) }
        }
    }
}
