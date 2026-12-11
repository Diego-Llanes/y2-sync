import SwiftUI

struct AlbumsPage: View {
    @Bindable var model: AppModel
    var body: some View {
        ScrollView { LazyVGrid(columns: [GridItem(.adaptive(minimum: Style.tile))]) {
            ForEach(model.found(model.library)) { a in Button { model.open(a) } label: { VStack { Cover(album: a); Text(a.title) } }.buttonStyle(.plain) }
        }.padding(Style.gap) }
    }
}
