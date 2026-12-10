import SwiftUI

/// Every song in one sortable list.
struct SongTable: View {
    @Bindable var model: AppModel
    @State private var picked = Set<Track.ID>()
    @State private var order = [KeyPathComparator(\Row.artist), KeyPathComparator(\Row.album)]
    @State private var editing: Album?

    struct Row: Identifiable {
        let track: Track, owner: Album
        let title: String, artist: String, album: String, kind: String
        let size: Int64, seconds: Int
        var id: Track.ID { track.id }
        init(_ t: Track, _ a: Album) {
            track = t; owner = a
            title = t.value(.title).isEmpty ? t.fileName : t.value(.title)
            artist = t.value(.artist).replacingOccurrences(of: ";", with: ", ")
            album = t.value(.album)
            kind = t.url.pathExtension.uppercased()
            size = t.remote.map { Int64($0.size) } ?? t.size
            seconds = t.tags.seconds
        }
        var time: String { String(format: "%d:%02d", seconds / 60, seconds % 60) }
    }

    var rows: [Row] {
        let q = plain(model.search)
        let repeatsOnly = model.filter == .dupes
        return model.shown.flatMap { a in a.tracks.filter { !repeatsOnly || $0.repeated || !a.copies.isEmpty }.map { Row($0, a) } }
            .filter { q.isEmpty || plain($0.title + $0.artist + $0.album).contains(q) }
            .sorted(using: order)
    }

    var body: some View {
        let rows = rows
        Table(rows, selection: $picked, sortOrder: $order) {
            TableColumn("Title", value: \.title) { r in
                HStack(spacing: 6) { Text(r.title).lineLimit(1); if r.track.repeated { Badge(text: "twice", color: .purple) } }
            }
            TableColumn("Artist", value: \.artist)
            TableColumn("Album", value: \.album)
            TableColumn("Time", value: \.seconds) { Text($0.time).monospacedDigit() }.width(50)
            TableColumn("Kind", value: \.kind).width(50)
            TableColumn("Size", value: \.size) { Text(fmt($0.size)).monospacedDigit() }.width(75)
        }
        .contextMenu(forSelectionType: Track.ID.self) { ids in
            let hit = rows.filter { ids.contains($0.id) }
            if let first = hit.first {
                Button("Show album") { model.look = .albums; model.selection = first.owner.id }
                Button("Edit info…") { editing = first.owner }.disabled(!model.idle)
            }
            if hit.contains(where: { $0.track.remote != nil }) {
                Divider()
                Button("Delete \(hit.count == 1 ? "song" : "\(hit.count) songs") from the Y2…", role: .destructive) { model.confirmDelete = hit.map(\.track) }.disabled(!model.idle)
            }
        } primaryAction: { ids in
            if let r = rows.first(where: { ids.contains($0.id) }), model.idle { editing = r.owner }
        }
        .onDeleteCommand {
            let hit = rows.filter { picked.contains($0.id) && $0.track.remote != nil }
            if model.idle, !hit.isEmpty { model.confirmDelete = hit.map(\.track) }
        }
        .sheet(item: $editing) { EditSheet(model: model, album: $0) }
    }
}

/// Like "Get Info": change the tags of an album and its songs by hand.
struct EditSheet: View {
    let model: AppModel
    let album: Album
    @Environment(\.dismiss) private var dismiss
    @State private var shared: [Field: String] = [:]   // only fields the user typed in
    @State private var songs: [Track.ID: [Field: String]] = [:]

    static let sharedFields: [Field] = [.album, .albumArtist, .artist, .genre, .date]

    /// The value every song has, or nil when they differ.
    func common(_ f: Field) -> String? {
        let v = Set(album.tracks.map { $0.value(f) })
        return v.count == 1 ? v.first : nil
    }
    func all(_ f: Field) -> Binding<String> {
        Binding(get: { shared[f] ?? common(f) ?? "" }, set: { v in
            if v == (common(f) ?? "") { shared[f] = nil } else { shared[f] = v }
        })
    }
    func one(_ t: Track, _ f: Field) -> Binding<String> {
        Binding(get: { songs[t.id]?[f] ?? t.value(f) }, set: { songs[t.id, default: [:]][f] = $0 })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Edit info").font(.title2.weight(.bold))
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 8) {
                ForEach(Self.sharedFields, id: \.self) { f in
                    GridRow {
                        Text(f == .artist ? "Artist (all songs)" : f.label).foregroundStyle(.secondary).gridColumnAlignment(.trailing)
                        TextField(common(f) == nil ? "Differs between songs. Leave empty to keep" : "", text: all(f))
                    }
                }
            }
            Text("Put a ; between names to list several artists or genres.").font(.caption).foregroundStyle(.secondary)
            Divider()
            ScrollView {
                Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 6) {
                    GridRow { Text("#"); Text("Title"); Text("Artist") }.font(.caption).foregroundStyle(.secondary)
                    ForEach(album.tracks) { t in
                        GridRow {
                            TextField("", text: one(t, .track)).frame(width: 44)
                            TextField(t.fileName, text: one(t, .title))
                            TextField("", text: one(t, .artist)).disabled(shared[.artist] != nil)
                        }
                    }
                }.padding(.trailing, 10)
            }
            HStack {
                Text(model.source == .device ? "Saves to the Y2." : "Saves to the files on this Mac.").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") { save() }.keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent).disabled(!model.idle)
            }
        }
        .textFieldStyle(.roundedBorder)
        .padding(22)
        .frame(width: 680, height: 600)
    }

    func save() {
        for t in album.tracks {
            for (f, v) in songs[t.id] ?? [:] { t.edit(f, v) }
            for (f, v) in shared { t.edit(f, v) }
        }
        dismiss()
        if album.appliedCount > 0 { model.save([album]) }
    }
}
