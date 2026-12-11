import SwiftUI

struct AlbumPage: View {
    @Bindable var model: AppModel
    @Bindable var album: Album
    var body: some View { Text(album.title).navigationTitle(album.title) }
}
