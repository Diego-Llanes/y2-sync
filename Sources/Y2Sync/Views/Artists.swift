import SwiftUI

/// Artists on the left, the chosen artist's albums on the right.
struct ArtistsPage: View {
    @Bindable var model: AppModel
    @State private var picked: String?

    struct Entry: Identifiable {
        let id: String          // lowercased name
        var name: String
        var albums: [Album] = []
        var songs: Int { albums.reduce(0) { $0 + $1.tracks.count } }
    }

    static func entries(_ list: [Album]) -> [Entry] {
        var by: [String: Entry] = [:]
        for a in list {
            let n = a.artist.trimmingCharacters(in: .whitespaces)
            let key = n.lowercased()
            by[key, default: Entry(id: key, name: n.isEmpty ? "Unknown Artist" : n)].albums.append(a)
        }
        return by.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    var body: some View {
        let list = model.found(model.library)
        let artists = Self.entries(list)
        if artists.isEmpty, !model.search.isEmpty {
            ContentUnavailableView.search(text: model.search)
        } else {
            let current = artists.first { $0.id == picked } ?? artists.first
            HStack(spacing: 0) {
                List(artists, selection: Binding(get: { current?.id }, set: { picked = $0 })) { e in
                    HStack(spacing: 10) {
                        Text(String(e.name.prefix(1)).uppercased())
                            .font(.callout.weight(.medium)).foregroundStyle(.secondary)
                            .frame(width: 28, height: 28)
                            .background(.quaternary, in: Circle())
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(e.name).lineLimit(1)
                            Text(count(e.albums.count, "album")).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 2)
                    .help(e.name)
                }
                .listStyle(.sidebar)
                .frame(width: 220)
                Divider()
                if let e = current {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 20) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(e.name).font(.largeTitle.bold()).lineLimit(2)
                                Text("\(count(e.albums.count, "album")), \(count(e.songs, "song"))")
                                    .font(.title3).foregroundStyle(.secondary).monospacedDigit()
                            }
                            AlbumGrid(model: model, albums: e.albums)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(Style.gap)
                    }
                } else {
                    Spacer()
                }
            }
        }
    }
}
