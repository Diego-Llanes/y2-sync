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

    enum Tab: String, CaseIterable { case album = "Album", songs = "Songs" }
    @State private var tab = Tab.album

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 14) {
                Cover(album: album).frame(width: 64, height: 64)
                VStack(alignment: .leading, spacing: 2) {
                    Text(album.title).font(.title3.weight(.semibold)).lineLimit(1)
                    Text(album.artist).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
            }
            .padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 12)
            Picker("Show", selection: $tab) { ForEach(Tab.allCases, id: \.self) { Text($0.rawValue) } }
                .pickerStyle(.segmented).labelsHidden().frame(width: 200)
                .padding(.horizontal, 20).padding(.bottom, 8)
            Group { if tab == .album { albumTab } else { songsTab } }
            Divider()
            HStack {
                Text(album.remoteFolder != nil ? "Saves to your Y2." : "Saves to the files on this Mac.").font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") { save() }.keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent).disabled(!model.idle)
            }
            .padding(.horizontal, 20).padding(.vertical, 12)
        }
        .frame(width: 560, height: 480)
    }

    var albumTab: some View {
        Form {
            Section {
                ForEach(Self.sharedFields, id: \.self) { f in
                    TextField(f == .artist ? "Artist (all songs)" : f.label, text: all(f), prompt: Text(common(f) == nil ? "Mixed" : ""))
                }
            } footer: {
                Text("Separate several artists or genres with a semicolon.").foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .formStyle(.grouped)
    }

    var songsTab: some View {
        Table(album.tracks) {
            TableColumn("#") { t in TextField("#", text: one(t, .track)) }.width(46)
            TableColumn("Title") { t in TextField(t.fileName, text: one(t, .title)) }
            TableColumn("Artist") { t in TextField("Artist", text: one(t, .artist)).disabled(shared[.artist] != nil) }
        }
        .textFieldStyle(.plain)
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

/// The tags of one song.
struct SongEditSheet: View {
    let model: AppModel
    let album: Album
    let track: Track
    @Environment(\.dismiss) private var dismiss
    @State private var typed: [Field: String] = [:]   // only fields the user changed

    func text(_ f: Field) -> Binding<String> {
        Binding(get: { typed[f] ?? track.value(f) }, set: { typed[f] = $0 == track.value(f) ? nil : $0 })
    }
    var onY2: Bool { track.remote != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 14) {
                Cover(album: album).frame(width: 64, height: 64)
                VStack(alignment: .leading, spacing: 2) {
                    Text(track.value(.title).isEmpty ? track.fileName : track.value(.title)).font(.title3.weight(.semibold)).lineLimit(1)
                    Text(album.title).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                    Text(track.fileName).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                        .help(track.remote?.path ?? track.url.path)
                }
                Spacer()
            }
            .padding(.horizontal, 20).padding(.top, 20)
            Form {
                Section {
                    ForEach([Field.title, .artist, .album, .albumArtist, .genre, .date], id: \.self) { f in TextField(f.label, text: text(f)) }
                    TextField("Track", text: text(.track))
                    TextField("Disc", text: text(.disc))
                } footer: {
                    Text("Separate several artists or genres with a semicolon.").foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .formStyle(.grouped)
            Divider()
            HStack {
                Text(onY2 ? "Saves this song to your Y2." : "Saves this song's file on this Mac.").font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") { save() }.keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent).disabled(!model.idle || typed.isEmpty)
            }
            .padding(.horizontal, 20).padding(.vertical, 12)
        }
        .frame(width: 500, height: 540)
    }

    func save() {
        let others = album.unsaved   // older changes to this album would be saved along
        for (f, v) in typed { track.edit(f, v) }
        dismiss()
        guard album.unsaved else { return }
        if others { DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { model.askSave([album]) } }
        else { model.save([album]) }
    }
}
