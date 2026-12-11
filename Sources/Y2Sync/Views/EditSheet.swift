import SwiftUI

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
                Text(album.remoteFolder != nil ? "Saves to the Y2." : "Saves to the files on this Mac.").font(.caption).foregroundStyle(.secondary)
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
