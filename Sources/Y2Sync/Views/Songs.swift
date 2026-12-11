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
        return model.library.flatMap { a in a.tracks.map { Row($0, a) } }
            .filter { q.isEmpty || plain($0.title + $0.artist + $0.album).contains(q) }
            .sorted(using: order)
    }

    var body: some View {
        let rows = rows
        Table(rows, selection: $picked, sortOrder: $order) {
            TableColumn("Title", value: \.title) { r in
                Text(r.title).lineLimit(1)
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
                Button("Show album") { model.open(first.owner) }
                Button("Edit info…") { model.editing = first.owner }.disabled(!model.idle)
            }
            if hit.contains(where: { $0.track.remote != nil }) {
                Divider()
                Button("Delete \(hit.count == 1 ? "song" : "\(hit.count) songs") from the Y2…", role: .destructive) { model.askDelete(hit.map(\.track)) }.disabled(!model.idle)
            }
        } primaryAction: { ids in
            if let r = rows.first(where: { ids.contains($0.id) }), model.idle { model.editing = r.owner }
        }
        .onDeleteCommand {
            let hit = rows.filter { picked.contains($0.id) && $0.track.remote != nil }
            if model.idle, !hit.isEmpty { model.askDelete(hit.map(\.track)) }
        }
    }
}
