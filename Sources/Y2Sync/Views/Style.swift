import SwiftUI

/// One look for the whole app: gray text and the accent color.
/// Red only for delete or failure, yellow only for a real warning. No other colors.
enum Style {
    static let gap: CGFloat = 20        // between page edges and content
    static let tile: CGFloat = 160      // smallest album tile
    static let corner: CGFloat = 8      // covers
    static let panel: CGFloat = 12      // floating bars and boxes
}

/// An album's cover, or a quiet placeholder.
struct Cover: View {
    let album: Album
    var corner = Style.corner
    var body: some View {
        Color.clear.aspectRatio(1, contentMode: .fit)
            .overlay {
                if let img = album.thumbnail { Image(nsImage: img).resizable().scaledToFill() }
                else {
                    Rectangle().fill(.quaternary)
                    Image(systemName: "music.note").font(.largeTitle).foregroundStyle(.tertiary)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: corner, style: .continuous).strokeBorder(.primary.opacity(0.08), lineWidth: 1))
            .accessibilityHidden(true)
            .onAppear { album.loadThumbnail() }
    }
}

extension View {
    /// Drop a picture on it to set the album's cover.
    func coverDrop(_ album: Album, hover: Binding<Bool>) -> some View {
        onDrop(of: ArtDrop.types, isTargeted: hover) { p in
            ArtDrop.handle(p) { album.setDroppedArt($0) }
            return true
        }
    }
    /// A floating frosted panel.
    func floating() -> some View {
        background(.regularMaterial, in: RoundedRectangle(cornerRadius: Style.panel, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Style.panel, style: .continuous).strokeBorder(.primary.opacity(0.08)))
            .shadow(color: .black.opacity(0.18), radius: 12, y: 4)
    }
}
