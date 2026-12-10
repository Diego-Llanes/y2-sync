import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct ContentView: View {
    @State private var model = AppModel.shared
    @State private var showSync = false
    @State private var dropHover = false

    var body: some View {
        NavigationSplitView {
            Sidebar(model: model, showSync: $showSync)
                .navigationSplitViewColumnWidth(min: 250, ideal: 270)
        } detail: {
            HStack(spacing: 0) {
                Group {
                    if model.root == nil { EmptyState(model: model, hover: dropHover) }
                    else if model.scanning {
                        if model.source == .device {
                            VStack(spacing: 8) {
                                ProgressView(value: Double(model.scanned), total: Double(max(model.scanTotal, 1)))
                                    .frame(width: 320)
                                Text(model.scanTotal == 0 ? "Listing files on the Y2…" : "Reading tags on the Y2… \(model.scanned) of \(model.scanTotal)")
                                Text("Slow only the first time. After that, only new songs are read.").font(.caption).foregroundStyle(.secondary)
                            }
                        } else {
                            ProgressView("Reading tags… \(model.scanned) tracks").controlSize(.large)
                        }
                    }
                    else if model.look == .songs { SongTable(model: model) }
                    else { AlbumGrid(model: model) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .onDrop(of: [.fileURL], isTargeted: $dropHover) { providers in
                    _ = providers.first?.loadObject(ofClass: URL.self) { url, _ in
                        if let url, url.hasDirectoryPath { DispatchQueue.main.async { model.open(url) } }
                    }
                    return true
                }
                if let a = model.albums.first(where: { $0.id == model.selection }) {
                    Divider()
                    AlbumDetail(model: model, album: a, close: { model.selection = nil }, onSave: { model.askSave([a]) })
                        .frame(width: 440)
                        .background(.background)
                        .id(a.id)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if model.job.running && !showSync { JobBar(job: model.job) }
            }
            .searchable(text: $model.search, prompt: "Find a song, album or artist")
            .toolbar {
                ToolbarItem {
                    Picker("View", selection: $model.look) {
                        ForEach(AppModel.Look.allCases, id: \.self) { Text($0.rawValue) }
                    }.pickerStyle(.segmented).disabled(model.albums.isEmpty)
                }
                ToolbarItem { Button { model.choose() } label: { Label("Choose Folder", systemImage: "folder") }.disabled(!model.idle) }
                ToolbarItem {
                    Picker("Show", selection: $model.filter) {
                        ForEach(model.filters, id: \.self) { Text($0.rawValue) }
                    }.pickerStyle(.segmented).disabled(model.albums.isEmpty)
                }
            }
        }
        .onAppear {
            model.device.start()
            let a = CommandLine.arguments
            if let i = a.firstIndex(of: "--open"), i + 1 < a.count { model.open(URL(fileURLWithPath: a[i + 1])) }
        }
        .onChange(of: model.device.musicFolders) {
            guard model.source == .folder else { return }
            let before = Dictionary(uniqueKeysWithValues: model.albums.map { ($0.id, $0.deviceMatch) })
            model.device.match(model.albums)
            // Newly found on the player: untick so it is not sent twice.
            for a in model.albums where a.deviceMatch != before[a.id] && a.allOnDevice { a.include = false }
        }
        .onChange(of: model.device.state) {
            // Plugged in with nothing open: show what is on it.
            if model.device.state == .ready, model.root == nil, !CommandLine.arguments.contains("--open") { model.openDevice() }
        }
        .sheet(isPresented: $showSync) { SyncSheet(model: model) }
        .alert("Save fixes to your files?", isPresented: Binding(get: { !model.confirmSave.isEmpty }, set: { if !$0 { model.confirmSave = [] } })) {
            Button("Save") { model.doSave() }
            Button("Cancel", role: .cancel) { model.confirmSave = [] }
        } message: {
            let files = model.confirmSave.reduce(0) { $0 + $1.tracks.filter { !$0.enabledChanges.isEmpty }.count }
            let art = model.confirmSave.filter { $0.droppedArt != nil }.count
            Text(model.saveMessage(files: files, art: art))
        }
        .alert("Delete \(model.confirmDelete.count == 1 ? "this song" : "\(model.confirmDelete.count) songs") from the Y2?", isPresented: Binding(get: { !model.confirmDelete.isEmpty }, set: { if !$0 { model.confirmDelete = [] } })) {
            Button("Delete", role: .destructive) { model.doDelete() }
            Button("Cancel", role: .cancel) { model.confirmDelete = [] }
        } message: { Text(deleteMessage) }
        .alert("Some songs were not deleted", isPresented: Binding(get: { model.deleteReport != nil }, set: { if !$0 { model.deleteReport = nil } })) {
            Button("OK", role: .cancel) { model.deleteReport = nil }
        } message: { Text(model.deleteReport ?? "") }
        .alert(model.saveReport.map { $0.failed.isEmpty ? "Saved" : $0.saved == 0 ? "Nothing was saved" : "Some songs were not saved" } ?? "", isPresented: Binding(get: { model.saveReport != nil }, set: { if !$0 { model.saveReport = nil } })) {
            if let dir = model.saveReport?.backupDir {
                Button("Show Backups") { NSWorkspace.shared.activateFileViewerSelecting([dir]); model.saveReport = nil }
            }
            Button("OK", role: .cancel) { model.saveReport = nil }
        } message: {
            if let r = model.saveReport {
                Text("\(r.saved) files fixed\(r.art > 0 ? ", \(r.art) covers added" : "").\(r.failed.isEmpty ? "" : "\n\nNot changed (\(r.failed.count)):\n" + r.failed.prefix(8).joined(separator: "\n") + (r.failed.count > 8 ? "\n…and \(r.failed.count - 8) more" : ""))\(r.backupDir != nil ? "\n\nOriginals are backed up in Y2Sync/backups." : "")")
            }
        }
    }
}

extension ContentView {
    var deleteMessage: String {
        let list = model.confirmDelete
        let names = list.prefix(5).map { "• " + ($0.remote?.path ?? $0.fileName) }.joined(separator: "\n")
        return names + (list.count > 5 ? "\n…and \(list.count - 5) more" : "")
            + "\n\nFrees \(fmt(list.reduce(0) { $0 + Int64($1.remote?.size ?? 0) })). A folder left with no songs is removed with its covers and lyrics."
            + "\n\nThis can't be undone, and nothing is kept on this Mac."
    }
}

struct EmptyState: View {
    let model: AppModel
    let hover: Bool
    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "music.note.list").font(.system(size: 54)).foregroundStyle(.secondary)
            Text("Drop a music folder here").font(.title2.weight(.semibold))
            Text("Y2 Sync reads it, suggests tag fixes, then copies it to your Y2.\nYour files on this Mac are never changed.")
                .multilineTextAlignment(.center).foregroundStyle(.secondary)
            Button("Choose Folder…") { model.choose() }.controlSize(.large).buttonStyle(.borderedProminent)
        }
        .padding(40)
        .background(RoundedRectangle(cornerRadius: 18).strokeBorder(style: StrokeStyle(lineWidth: 2, dash: [8]))
            .foregroundStyle(hover ? Color.accentColor : Color.secondary.opacity(0.3)))
        .padding(40)
    }
}

// MARK: - Sidebar

struct Sidebar: View {
    @Bindable var model: AppModel
    @Binding var showSync: Bool
    @AppStorage("keepBackups") private var keepBackups = false

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            DeviceCard(device: model.device)
            VStack(spacing: 6) {
                Button { model.openDevice() } label: {
                    Label("Music on the Y2", systemImage: "ipod").frame(maxWidth: .infinity)
                }.disabled(model.device.state != .ready || !model.idle)
                Button { model.choose() } label: {
                    Label("Add music from this Mac…", systemImage: "plus").frame(maxWidth: .infinity)
                }.disabled(!model.idle)
            }
            if !model.albums.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(model.source == .device ? "On the Y2" : "This folder").font(.headline)
                    if model.source == .folder {
                        Text(model.root?.path(percentEncoded: false) ?? "").font(.caption).foregroundStyle(.secondary).lineLimit(2).truncationMode(.middle)
                    }
                    stat("Albums", "\(model.albums.count)")
                    stat("Tracks", "\(model.albums.reduce(0) { $0 + $1.tracks.count })")
                    stat("Fixes to review", "\(model.albums.reduce(0) { $0 + $1.pendingCount })")
                    stat("Fixes applied", "\(model.albums.reduce(0) { $0 + $1.appliedCount })")
                    stat("Missing art", "\(model.albums.filter { !$0.hasArt }.count)")
                    if model.source == .device {
                        stat("With duplicates", "\(model.albums.filter { !$0.copies.isEmpty || $0.tracks.contains(where: \.repeated) }.count)")
                    }
                    if model.source == .folder {
                        stat("On Y2", "\(model.albums.filter(\.allOnDevice).count)")
                        stat("Maybe on Y2", "\(model.albums.filter { if case .maybe = $0.deviceMatch { true } else { false } }.count)")
                    }
                }
                if model.albums.contains(where: { $0.checkedPendingCount > 0 }) {
                    Button { withAnimation { model.albums.forEach { $0.applyChecked() } } } label: {
                        Label("Apply all ticked fixes", systemImage: "checkmark.circle").frame(maxWidth: .infinity)
                    }
                }
                if !model.unsaved.isEmpty {
                    Button { model.askSave(model.unsaved) } label: {
                        Label(model.source == .device ? "Save applied fixes to Y2" : "Save applied fixes to files", systemImage: "square.and.arrow.down").frame(maxWidth: .infinity)
                    }.disabled(!model.idle)
                    Toggle("Keep backups of changed files", isOn: $keepBackups).font(.caption)
                }
                if model.source == .folder {
                    HStack {
                        Button("Select all") { model.shown.forEach { $0.include = true } }
                        Button("None") { model.shown.forEach { $0.include = false } }
                    }.controlSize(.small)
                }
            }
            Spacer()
            if model.source == .folder {
            VStack(alignment: .leading, spacing: 8) {
                Text("\(model.chosen.count) albums · \(fmt(model.chosenBytes))").font(.callout.weight(.medium))
                if model.device.state == .ready, model.chosenBytes > model.device.freeBytes {
                    Label("Too big for free space", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange).font(.caption)
                }
                Button { model.syncer.reset(); showSync = true } label: {
                    Label("Sync to Y2", systemImage: "arrow.down.to.line.circle.fill").frame(maxWidth: .infinity)
                }
                .controlSize(.large).buttonStyle(.borderedProminent)
                .disabled(!model.idle || model.device.state != .ready || model.chosen.isEmpty || model.chosenBytes > model.device.freeBytes)
            }
            }
        }
        .padding()
    }

    func stat(_ k: String, _ v: String) -> some View {
        HStack { Text(k).foregroundStyle(.secondary); Spacer(); Text(v).monospacedDigit() }.font(.callout)
    }
}

struct DeviceCard: View {
    let device: Device
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: "ipod").font(.title)
                    .foregroundStyle(device.state == .ready ? Color.green : .secondary)
                VStack(alignment: .leading) {
                    Text(device.state == .ready ? (device.model.isEmpty ? "Y2" : device.model) : "Y2").font(.headline)
                    Text(status).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if device.state == .connecting || device.state == .plugged { ProgressView().controlSize(.small) }
            }
            if device.state == .ready, device.totalBytes > 0 {
                ProgressView(value: Double(device.totalBytes - device.freeBytes), total: Double(device.totalBytes))
                Text("\(fmt(device.freeBytes)) free of \(fmt(device.totalBytes)) · \(device.musicFolders.count) folders in Music")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if case .error = device.state {
                Button("Try again") { device.connect() }.controlSize(.small)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(.quaternary.opacity(0.5)))
    }

    var status: String {
        switch device.state {
        case .absent: "Not plugged in"
        case .plugged, .connecting: "Connecting…"
        case .ready: "Connected · SD card"
        case .error(let m): m
        }
    }
}

// MARK: - Grid

struct AlbumGrid: View {
    @Bindable var model: AppModel
    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 170, maximum: 210), spacing: 18)], spacing: 22) {
                ForEach(model.shown) { a in
                    AlbumCard(album: a, selected: model.selection == a.id)
                        .onTapGesture { model.selection = a.id }
                        .contextMenu {
                            if a.remoteFolder != nil {
                                Button("Delete from the Y2…", role: .destructive) { model.confirmDelete = a.tracks }.disabled(!model.idle)
                            }
                        }
                }
            }
            .padding(20)
        }
    }
}

struct AlbumCard: View {
    @Bindable var album: Album
    let selected: Bool
    @State private var artHover = false
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .topLeading) {
                ArtView(album: album).aspectRatio(1, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(artHover ? Color.green : selected ? Color.accentColor : .clear, lineWidth: 3))
                    .onDrop(of: ArtDrop.types, isTargeted: $artHover) { p in
                        ArtDrop.handle(p) { album.setDroppedArt($0) }
                        return true
                    }
                if album.remoteFolder == nil {
                Toggle("", isOn: $album.include).toggleStyle(.checkbox).labelsHidden()
                    .padding(6).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 6)).padding(6)
                }
            }
            Text(album.title).font(.callout.weight(.semibold)).lineLimit(1)
            Text(album.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            HStack(spacing: 4) {
                if album.pendingCount > 0 { Badge(text: "\(album.pendingCount) to review", color: .orange) }
                else if album.appliedCount > 0 { Badge(text: "fixed", color: .green) }
                if !album.hasArt { Badge(text: "no art", color: .red) }
                if !album.copies.isEmpty { Badge(text: "\(album.copies.count + 1) copies", color: .purple) }
                else if album.tracks.contains(where: \.repeated) { Badge(text: "song twice", color: .purple) }
                switch album.deviceMatch {
                case .same(_, 0): Badge(text: "on Y2", color: .green)
                case .same: Badge(text: "partly on Y2", color: .teal)
                case .maybe: Badge(text: "maybe on Y2", color: .teal)
                case .none: EmptyView()
                }
            }
        }
        .opacity(album.include || album.remoteFolder != nil ? 1 : 0.55)
        .contentShape(Rectangle())
    }
}

struct Badge: View {
    let text: String; let color: Color
    var body: some View {
        Text(text).font(.caption2.weight(.semibold)).padding(.horizontal, 6).padding(.vertical, 2)
            .background(color.opacity(0.18), in: Capsule()).foregroundStyle(color)
    }
}

struct ArtView: View {
    let album: Album
    var body: some View {
        ZStack {
            if let img = album.thumbnail { Image(nsImage: img).resizable().scaledToFill() }
            else {
                Rectangle().fill(.quaternary)
                Image(systemName: album.hasArt ? "photo" : "music.note").font(.largeTitle).foregroundStyle(.tertiary)
            }
        }
        .onAppear { album.loadThumbnail() }
    }
}

// MARK: - Detail

struct AlbumDetail: View {
    let model: AppModel
    @Bindable var album: Album
    var close: () -> Void = {}
    var onSave: () -> Void = {}
    @State private var artHover = false
    @State private var editing = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ArtView(album: album).frame(width: 220, height: 220).clipShape(RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(artHover ? Color.accentColor : .clear, lineWidth: 3))
                    .overlay(alignment: .bottom) {
                        Text(album.artFile != nil ? "Drop to replace cover" : "Drop an image to add a cover")
                            .font(.caption2).padding(4).background(.ultraThinMaterial, in: Capsule()).padding(6)
                    }
                    .frame(maxWidth: .infinity)
                    .onDrop(of: ArtDrop.types, isTargeted: $artHover) { p in
                        ArtDrop.handle(p) { album.setDroppedArt($0) }
                        return true
                    }
                if album.droppedArt != nil, album.appliedCount == 0 {
                    Button { onSave() } label: { Label(album.remoteFolder != nil ? "Save cover to the Y2" : "Save cover to my files", systemImage: "square.and.arrow.down") }
                        .controlSize(.small).frame(maxWidth: .infinity)
                }
                if let e = album.artError {
                    Label(e, systemImage: "xmark.octagon.fill").font(.caption).foregroundStyle(.red).frame(maxWidth: .infinity)
                }

                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .top) {
                        Text(album.title).font(.title2.weight(.bold))
                        Spacer()
                        Button { close() } label: { Image(systemName: "xmark.circle.fill").font(.title3) }
                            .buttonStyle(.plain).foregroundStyle(.secondary).help("Close")
                    }
                    Text(album.artist).font(.title3).foregroundStyle(.secondary)
                    Text([album.year, album.genres.replacingOccurrences(of: ";", with: ", "), "\(album.tracks.count) tracks", fmt(album.size)]
                        .filter { !$0.isEmpty }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                    Text(album.remoteFolder.map { "On the Y2: SD Card/\($0)" } ?? "→ SD Card/Music/\(album.destinationFolder)").font(.caption.monospaced()).foregroundStyle(.secondary).padding(.top, 4)
                    deviceNote
                }

                HStack {
                    Button { editing = true } label: { Label("Edit info", systemImage: "pencil") }
                    if album.remoteFolder != nil {
                        Button(role: .destructive) { model.confirmDelete = album.tracks } label: { Label("Delete from Y2…", systemImage: "trash") }
                    }
                }.disabled(!model.idle)

                if !album.copies.isEmpty { copiesBox }

                ForEach(album.warnings, id: \.self) { w in
                    Label(w, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange).font(.callout)
                }

                if album.pendingCount + album.appliedCount > 0 { fixList }

                Text("Tracks").font(.headline)
                ForEach(album.tracks) { t in
                    TrackRow(track: t).contextMenu {
                        Button("Edit info…") { editing = true }.disabled(!model.idle)
                        if t.remote != nil {
                            Button("Delete from the Y2…", role: .destructive) { model.confirmDelete = [t] }.disabled(!model.idle)
                        }
                    }
                }
            }
            .padding()
        }
        .sheet(isPresented: $editing) { EditSheet(model: model, album: album) }
    }

    /// This album beside its other copies, so one can be picked to go.
    var copiesBox: some View {
        let others = model.albums.filter { album.copies.contains($0.id) }
        return VStack(alignment: .leading, spacing: 8) {
            Label("The Y2 has \(others.count + 1) copies of these songs", systemImage: "square.on.square").font(.headline).foregroundStyle(.purple)
            ForEach([album] + others) { a in
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(a.id == album.id ? "\(a.title) (this one)" : a.title).font(.callout.weight(.medium)).lineLimit(1)
                        Text("\(a.formats) · \(a.tracks.count) songs · \(fmt(a.tracks.reduce(0) { $0 + Int64($1.remote?.size ?? 0) }))").font(.caption).foregroundStyle(.secondary)
                        Text(a.remoteFolder ?? "").font(.caption2.monospaced()).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    }
                    Spacer()
                    if a.id != album.id { Button("Show") { model.selection = a.id }.controlSize(.small) }
                    Button("Delete…", role: .destructive) { model.confirmDelete = a.tracks }.controlSize(.small).disabled(!model.idle)
                }
            }
            Text("Keep one. FLAC sounds best but takes more room. Check the song counts first.").font(.caption).foregroundStyle(.secondary)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(.purple.opacity(0.08)))
    }

    @ViewBuilder var deviceNote: some View {
        switch album.deviceMatch {
        case .same(let f, let n): Label(n == 0 ? "Already on the Y2 in “\(f)”." : "Partly on the Y2 in “\(f)”. Only the \(n) missing songs will be sent.", systemImage: "checkmark.circle").font(.caption).foregroundStyle(.green)
        case .maybe(let f): Label("Might already be on the Y2 as “\(f)”.", systemImage: "questionmark.circle").font(.caption).foregroundStyle(.teal)
        case .none: EmptyView()
        }
    }

    var fixList: some View {
        let pending = groupedFixes(applied: false), applied = groupedFixes(applied: true)
        return VStack(alignment: .leading, spacing: 12) {
            if !pending.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Suggested fixes").font(.headline)
                        Spacer()
                        Button("Tick all") { setTicks(true) }.controlSize(.small)
                        Button("Untick all") { setTicks(false) }.controlSize(.small)
                    }
                    Text("Tick the ones you want, then press Apply.").font(.caption).foregroundStyle(.secondary)
                    ForEach(pending, id: \.key) { g in FixGroupRow(group: g, album: album) }
                    Button {
                        withAnimation { album.applyChecked() }
                    } label: {
                        Label("Apply \(album.checkedPendingCount) fixes", systemImage: "checkmark.circle.fill").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent).controlSize(.large)
                    .disabled(album.checkedPendingCount == 0)
                }
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 10).fill(.orange.opacity(0.08)))
            }
            if !applied.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Label("Applied fixes", systemImage: "checkmark.seal.fill").font(.headline).foregroundStyle(.green)
                        Spacer()
                        Button("Undo") { withAnimation { album.undoApplied() } }.controlSize(.small)
                    }
                    ForEach(applied, id: \.key) { g in
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(g.field.label).font(.caption.weight(.semibold)).frame(width: 80, alignment: .leading)
                            Text(g.new.replacingOccurrences(of: ";", with: " ; ")).font(.callout)
                            if g.count > 1 { Text("× \(g.count)").font(.caption).foregroundStyle(.secondary) }
                        }
                    }
                    Text(album.remoteFolder != nil ? "Not on the Y2 yet. Press Save to write them." : "Sent to the Y2 on sync. Not in your files yet.")
                        .font(.caption).foregroundStyle(.secondary)
                    Button { onSave() } label: {
                        Label(album.remoteFolder != nil ? "Save to the Y2" : "Save to my files", systemImage: "square.and.arrow.down").frame(maxWidth: .infinity)
                    }.controlSize(.large)
                }
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 10).fill(.green.opacity(0.08)))
            }
        }
    }

    struct FixGroup { let key: String; let field: Field; let old: String; let new: String; let reason: String; let count: Int }

    /// Same change on many tracks shows once.
    func groupedFixes(applied: Bool) -> [FixGroup] {
        var order: [String] = []; var map: [String: FixGroup] = [:]
        for t in album.tracks { for f in t.fixes where f.applied == applied {
            let k = "\(f.field.rawValue)|\(f.old)|\(f.new)"
            if let g = map[k] { map[k] = FixGroup(key: k, field: g.field, old: g.old, new: g.new, reason: g.reason, count: g.count + 1) }
            else { order.append(k); map[k] = FixGroup(key: k, field: f.field, old: f.old, new: f.new, reason: f.reason, count: 1) }
        } }
        return order.compactMap { map[$0] }
    }

    func setTicks(_ on: Bool) { for t in album.tracks { for i in t.fixes.indices where !t.fixes[i].applied { t.fixes[i].enabled = on } } }
}

struct FixGroupRow: View {
    let group: AlbumDetail.FixGroup
    let album: Album

    var isOn: Binding<Bool> {
        Binding(get: { album.tracks.contains { $0.fixes.contains { matches($0) && !$0.applied && $0.enabled } } },
                set: { v in for t in album.tracks { for i in t.fixes.indices where matches(t.fixes[i]) && !t.fixes[i].applied { t.fixes[i].enabled = v } } })
    }
    func matches(_ f: Fix) -> Bool { f.field == group.field && f.old == group.old && f.new == group.new }

    var body: some View {
        Toggle(isOn: isOn) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(group.field.label).font(.caption.weight(.semibold))
                    if group.count > 1 { Text("× \(group.count) tracks").font(.caption).foregroundStyle(.secondary) }
                }
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(group.old.isEmpty ? "(empty)" : group.old).strikethrough().foregroundStyle(.secondary)
                    Image(systemName: "arrow.right").font(.caption2)
                    Text(group.new.replacingOccurrences(of: ";", with: " ; ")).fontWeight(.medium)
                }.font(.callout)
                Text(group.reason).font(.caption).foregroundStyle(.secondary)
            }
        }.toggleStyle(.checkbox)
    }
}

struct TrackRow: View {
    let track: Track
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(track.value(.track).split(separator: "/").first.map(String.init) ?? "").frame(width: 24, alignment: .trailing)
                .foregroundStyle(.secondary).monospacedDigit()
            VStack(alignment: .leading, spacing: 1) {
                Text(track.value(.title).isEmpty ? track.fileName : track.value(.title)).lineLimit(1)
                Text(track.value(.artist).replacingOccurrences(of: ";", with: ", ")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            if track.repeated { Badge(text: "twice", color: .purple) }
            if !track.fixes.filter(\.applied).isEmpty { Image(systemName: "checkmark.seal.fill").foregroundStyle(.green).font(.caption) }
            if !track.tags.hasEmbeddedArt { Image(systemName: "photo.badge.exclamationmark").foregroundStyle(.tertiary).font(.caption).help("No embedded cover") }
            Text(duration).font(.caption).foregroundStyle(.secondary).monospacedDigit()
        }
        .help(track.url.path)
    }
    var duration: String { String(format: "%d:%02d", track.tags.seconds / 60, track.tags.seconds % 60) }
}

// MARK: - Sync sheet

struct SyncSheet: View {
    @Bindable var model: AppModel
    @Environment(\.dismiss) var dismiss
    var s: Syncer { model.syncer }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(s.running ? "Syncing to Y2…" : s.finished ? "Sync finished" : "Ready to sync").font(.title2.weight(.bold))
            if !s.running && !s.finished {
                VStack(alignment: .leading, spacing: 6) {
                    Text("\(model.chosen.count) albums, \(model.chosen.reduce(0) { $0 + $1.tracks.count }) tracks, \(fmt(model.chosenBytes)).")
                    Text("\(model.chosen.reduce(0) { $0 + $1.appliedCount }) applied tag fixes will be written to the copies sent.")
                    let pend = model.chosen.reduce(0) { $0 + $1.pendingCount }
                    if pend > 0 {
                        Label("\(pend) suggested fixes are not applied and will be left as they are.", systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                    }
                    Text("Nothing on the player is deleted or overwritten. Files already there are skipped.").foregroundStyle(.secondary)
                    Toggle("Read every file back to check it (slower, safer)", isOn: Bindable(s).verify)
                }
            } else {
                if s.running { JobBar(job: s.job, canStop: false) }
                Text("\(s.sent) sent · \(s.skipped) already there · \(s.failed) failed").font(.caption).foregroundStyle(.secondary)
            }
            ScrollViewReader { proxy in
                List(s.log) { l in
                    HStack(alignment: .firstTextBaseline) {
                        Image(systemName: l.ok == true ? "checkmark.circle.fill" : l.ok == false ? "xmark.octagon.fill" : "info.circle")
                            .foregroundStyle(l.ok == true ? .green : l.ok == false ? .red : .secondary)
                        Text(l.text).font(.caption).textSelection(.enabled)
                    }.id(l.id)
                }
                .frame(minHeight: 220)
                .onChange(of: s.log.count) { if let last = s.log.last { proxy.scrollTo(last.id) } }
            }
            HStack {
                if s.running {
                    Text("Keep the Y2 plugged in.").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("Stop after this file") { s.job.cancel() }.disabled(s.job.cancelRequested)
                } else {
                    Spacer()
                    Button(s.finished ? "Close" : "Cancel") { s.finished = false; dismiss() }.keyboardShortcut(.cancelAction)
                    if !s.finished {
                        Button("Sync Now") { s.run(albums: model.chosen, device: model.device) {} }
                            .keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
                    }
                }
            }
        }
        .padding(22)
        .frame(width: 620, height: 520)
        .interactiveDismissDisabled(s.running)
    }
}
