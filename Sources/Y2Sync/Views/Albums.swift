import SwiftUI

/// The Y2's albums as a roomy grid of covers.
struct AlbumsPage: View {
    @Bindable var model: AppModel
    var body: some View {
        let list = model.found(model.library)
        if list.isEmpty, !model.search.isEmpty {
            ContentUnavailableView.search(text: model.search)
        } else {
            ScrollView {
                AlbumGrid(model: model, albums: list).padding(Style.gap)
            }
        }
    }
}

/// Tiles from `Style.tile` to about 220 points wide.
struct AlbumGrid: View {
    let model: AppModel
    let albums: [Album]
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: Style.tile, maximum: 220), spacing: 20, alignment: .top)],
                  alignment: .leading, spacing: 24) {
            ForEach(albums) { AlbumTile(model: model, album: $0) }
        }
    }
}

/// A cover with its title and artist. Click to open; drop a picture to set the cover.
struct AlbumTile: View {
    let model: AppModel
    let album: Album
    @State private var hover = false
    @State private var dropping = false

    var body: some View {
        Button { model.open(album) } label: {
            VStack(alignment: .leading, spacing: 8) {
                Cover(album: album)
                    .brightness(hover ? 0.04 : 0)
                    .shadow(color: .black.opacity(hover ? 0.22 : 0.08), radius: hover ? 8 : 3, y: hover ? 4 : 1)
                    .overlay {
                        RoundedRectangle(cornerRadius: Style.corner, style: .continuous)
                            .strokeBorder(Color.accentColor, lineWidth: 3).opacity(dropping ? 1 : 0)
                    }
                VStack(alignment: .leading, spacing: 2) {
                    Text(album.title).font(.callout.weight(.medium)).lineLimit(1)
                    Text(album.artist).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hover = h } }
        .coverDrop(album, hover: $dropping)
        .help("\(album.title)\n\(album.artist)")
        .accessibilityLabel("\(album.title), \(album.artist)")
        .contextMenu {
            Button("Open") { model.open(album) }
            Button("Edit Info…") { model.editing = album }.disabled(!model.idle)
            Button("Look Up Online…") { model.askLookup([album]) }.disabled(!model.idle || !album.canLookUp)
            Divider()
            Button("Delete from Y2…", role: .destructive) { model.askDelete(album.tracks) }.disabled(!model.idle)
        }
    }
}
