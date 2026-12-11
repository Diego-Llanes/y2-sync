import SwiftUI

/// Every song in one sortable list.
struct SongsPage: View {
    @Bindable var model: AppModel
    @State private var picked = Set<Track.ID>()
    @State private var order = [KeyPathComparator(\Row.artist), KeyPathComparator(\Row.album)]

    struct Row: Identifiable {
        let track: Track, owner: Album
        let title: String, artist: String, album: String, kind: String
        let size: Int64, seconds: Int
        let key: String
        var id: Track.ID { track.id }
        init(_ t: Track, _ a: Album) {
            track = t; owner = a
            title = t.value(.title).isEmpty ? t.fileName : t.value(.title)
            artist = t.value(.artist).replacingOccurrences(of: ";", with: ", ")
            album = t.value(.album)
            kind = t.url.pathExtension.uppercased()
            size = t.remote.map { Int64($0.size) } ?? t.size
            seconds = t.tags.seconds
            key = plain(title + artist + album)
        }
        var time: String { clock(seconds) }
    }

    /// Built once per redraw.
    private func rows() -> [Row] {
        let q = plain(model.search)
        return model.library.flatMap { a in a.tracks.map { Row($0, a) } }
            .filter { q.isEmpty || $0.key.contains(q) }
            .sorted(using: order)
    }

    var body: some View {
        let rows = rows()
        Table(rows, selection: $picked, sortOrder: $order) {
            TableColumn("Title", value: \.title) { r in
                Text(r.title).lineLimit(1).help(r.title)
            }.width(min: 140, ideal: 260)
            TableColumn("Artist", value: \.artist) { r in
                Text(r.artist).foregroundStyle(.secondary).lineLimit(1).help(r.artist)
            }.width(min: 100, ideal: 180)
            TableColumn("Album", value: \.album) { r in
                Text(r.album).foregroundStyle(.secondary).lineLimit(1).help(r.album)
            }.width(min: 100, ideal: 200)
            TableColumn("Time", value: \.seconds) { r in
                Text(r.time).foregroundStyle(.secondary).monospacedDigit()
            }.width(min: 44, ideal: 54, max: 70)
            TableColumn("Kind", value: \.kind) { r in
                Text(r.kind).foregroundStyle(.secondary)
            }.width(min: 44, ideal: 54, max: 70)
            TableColumn("Size", value: \.size) { r in
                Text(fmt(r.size)).foregroundStyle(.secondary).monospacedDigit()
            }.width(min: 60, ideal: 75, max: 100)
        }
        .overlay {
            if rows.isEmpty, !model.search.isEmpty { ContentUnavailableView.search(text: model.search) }
        }
        .contextMenu(forSelectionType: Track.ID.self) { ids in
            let hit = rows.filter { ids.contains($0.id) }
            if let first = hit.first {
                Button("Show Album") { model.open(first.owner) }
                if hit.count == 1 { Button("Edit Song Info…") { model.editingSong = first.track }.disabled(!model.idle) }
                Button("Edit Album Info…") { model.editing = first.owner }.disabled(!model.idle)
            }
            if hit.contains(where: { $0.track.remote != nil }) {
                Divider()
                Button(hit.count == 1 ? "Delete Song from Y2…" : "Delete \(hit.count) Songs from Y2…", role: .destructive) {
                    model.askDelete(hit.map(\.track))
                }.disabled(!model.idle)
            }
        } primaryAction: { ids in
            if let r = rows.first(where: { ids.contains($0.id) }), model.idle { model.editingSong = r.track }
        }
        .onDeleteCommand {
            let hit = rows.filter { picked.contains($0.id) && $0.track.remote != nil }
            if model.idle, !hit.isEmpty { model.askDelete(hit.map(\.track)) }
        }
    }
}
