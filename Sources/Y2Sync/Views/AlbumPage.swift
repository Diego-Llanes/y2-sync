import SwiftUI
import AppKit

/// One album: cover, details, quiet notes, and its songs.
struct AlbumPage: View {
    @Bindable var model: AppModel
    @Bindable var album: Album
    @State private var hover = false
    @State private var dropping = false

    private var onY2: Bool { album.remoteFolder != nil }

    private var details: String {
        let secs = album.tracks.reduce(0) { $0 + $1.tags.seconds }
        let bytes = album.tracks.reduce(Int64(0)) { $0 + ($1.remote.map { Int64($0.size) } ?? $1.size) }
        var parts: [String] = []
        if !album.year.isEmpty { parts.append(album.year) }
        let g = album.genres.replacingOccurrences(of: ";", with: ", ")
        if !g.isEmpty { parts.append(g) }
        if !album.tracks.isEmpty {
            let mins = secs > 0 ? ", \(max(1, Int((Double(secs) / 60).rounded()))) min" : ""
            parts.append(count(album.tracks.count, "song") + mins)
            parts.append(fmt(bytes))
        }
        return parts.joined(separator: " · ")
    }

    private var discs: [(disc: Int, tracks: [Track])] {
        let by = Dictionary(grouping: album.tracks) { $0.tags.discNumber }
        return by.keys.sorted().map { ($0, by[$0]!) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                header
                notes
                songs
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Style.gap)
        }
        .navigationTitle(album.title)
        .navigationSubtitle(album.artist)
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 24) {
            Cover(album: album)
                .frame(width: 200, height: 200)
                .overlay {
                    RoundedRectangle(cornerRadius: Style.corner, style: .continuous)
                        .strokeBorder(Color.accentColor, lineWidth: 3).opacity(dropping ? 1 : 0)
                }
                .overlay(alignment: .bottom) {
                    if hover || dropping {
                        Text("Drop a picture to change the cover")
                            .font(.caption).foregroundStyle(.secondary)
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(.regularMaterial, in: Capsule())
                            .padding(8)
                            .transition(.opacity)
                    }
                }
                .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hover = h } }
                .coverDrop(album, hover: $dropping)
            VStack(alignment: .leading, spacing: 4) {
                Text(album.title).font(.largeTitle.bold()).lineLimit(2).help(album.title)
                Text(album.artist).font(.title3).foregroundStyle(.secondary).lineLimit(1)
                Text(details).foregroundStyle(.secondary).monospacedDigit().lineLimit(2)
                    .help(onY2 ? "SD Card/" + (album.remoteFolder ?? "") : album.folder.path)
                    .padding(.top, 2)
                Spacer(minLength: 12)
                HStack(spacing: 8) {
                    Button("Edit Info") { model.editing = album }.disabled(!model.idle)
                    Menu {
                        Button("Look Up Online…") { model.askLookup([album]) }.disabled(!model.idle || !album.canLookUp)
                        Divider()
                        if onY2 {
                            Button("Delete from Y2…", role: .destructive) { model.askDelete(album.tracks) }.disabled(!model.idle)
                        } else {
                            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([album.folder]) }
                        }
                    } label: { Label("More", systemImage: "ellipsis") }
                        .labelStyle(.iconOnly).menuStyle(.borderlessButton).menuIndicator(.hidden)
                        .fixedSize().help("More actions")
                }
            }
            .frame(maxWidth: .infinity, minHeight: 200, alignment: .leading)
        }
    }

    @ViewBuilder private var notes: some View {
        let lines = VStack(alignment: .leading, spacing: 6) {
            if album.pendingCount > 0 {
                note { Text(count(album.pendingCount, "suggested fix")).foregroundStyle(.secondary)
                    Button("Review…") { model.reviewing = album }.buttonStyle(.link) }
            }
            if !album.gaps.isEmpty {
                note { Text(album.gaps.joined(separator: " · ")).foregroundStyle(.secondary)
                    if album.canLookUp { Button("Look Up Online…") { model.askLookup([album]) }.buttonStyle(.link).disabled(!model.idle) } }
            }
            if let s = album.lookupNote { note { Text(s).foregroundStyle(.secondary) } }
            if album.unsaved {
                note { Text("Changes not saved yet").foregroundStyle(.secondary)
                    Button("Save…") { model.askSave([album]) }.buttonStyle(.link).disabled(!model.idle) }
            }
            if !onY2 {
                switch album.deviceMatch {
                case .none: EmptyView()
                case .same(_, let missing):
                    note(symbol: "checkmark.circle") {
                        Text(missing == 0 ? "On your Y2" : "Partly on your Y2: \(count(missing, "song")) to add").foregroundStyle(.secondary)
                    }
                case .maybe(let f):
                    note(symbol: "questionmark.circle") { Text("May already be on your Y2 as “\(f)”").foregroundStyle(.secondary) }
                }
            }
            ForEach(album.warnings.filter { album.hasArt || !$0.hasPrefix("No cover") }, id: \.self) { w in
                note(symbol: "exclamationmark.triangle", tint: .yellow) { Text(w).foregroundStyle(.secondary) }
            }
            if let e = album.artError {
                note(symbol: "exclamationmark.triangle", tint: .red) { Text(e).foregroundStyle(.red) }
            }
            if !album.copies.isEmpty {
                note(symbol: "doc.on.doc") {
                    Text("Your Y2 has another copy of this album").foregroundStyle(.secondary)
                    Button("Show Duplicates") { model.go(.duplicates) }.buttonStyle(.link)
                }
            }
        }
        .font(.callout)
        lines
    }

    private func note<C: View>(symbol: String? = nil, tint: Color = .secondary, @ViewBuilder _ content: () -> C) -> some View {
        HStack(spacing: 6) {
            if let symbol { Image(systemName: symbol).foregroundStyle(tint).accessibilityHidden(true) }
            content()
        }
    }

    @ViewBuilder private var songs: some View {
        if album.tracks.isEmpty {
            Text("No songs").foregroundStyle(.secondary)
        } else {
            let multi = discs.count > 1
            VStack(alignment: .leading, spacing: 0) {
                ForEach(discs, id: \.disc) { d in
                    if multi {
                        Text("Disc \(max(d.disc, 1))").font(.caption.weight(.medium)).foregroundStyle(.secondary)
                            .padding(.top, 12).padding(.bottom, 4).padding(.horizontal, 8)
                    }
                    ForEach(d.tracks) { t in
                        TrackRow(model: model, album: album, track: t, onY2: onY2)
                        Divider().padding(.horizontal, 8)
                    }
                }
            }
        }
    }
}

private struct TrackRow: View {
    let model: AppModel
    let album: Album
    let track: Track
    let onY2: Bool
    @State private var hover = false

    var body: some View {
        let title = track.value(.title).isEmpty ? track.fileName : track.value(.title)
        let artist = track.value(.artist).replacingOccurrences(of: ";", with: ", ")
        let same = plain(artist) == plain(album.artist.replacingOccurrences(of: ";", with: ", "))
        HStack(spacing: 12) {
            Text(track.value(.track).split(separator: "/").first.map(String.init) ?? "")
                .foregroundStyle(.secondary).monospacedDigit().frame(width: 28, alignment: .trailing)
            Text(title).lineLimit(1).help(title)
            if !artist.isEmpty, !same {
                Text(artist).foregroundStyle(.secondary).lineLimit(1).help(artist)
            }
            Spacer(minLength: 8)
            if track.repeated {
                Image(systemName: "doc.on.doc").foregroundStyle(.tertiary)
                    .help("This song is here twice").accessibilityLabel("This song is here twice")
            }
            Text(clock(track.tags.seconds)).foregroundStyle(.secondary).monospacedDigit()
        }
        .padding(.horizontal, 8)
        .frame(height: 34)
        .background(hover ? AnyShapeStyle(.quaternary.opacity(0.6)) : AnyShapeStyle(.clear), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .onTapGesture(count: 2) { if model.idle { model.editingSong = track } }
        .contextMenu {
            Button("Edit Info…") { model.editingSong = track }.disabled(!model.idle)
            if onY2 {
                Divider()
                Button("Delete from Y2…", role: .destructive) { model.askDelete([track]) }.disabled(!model.idle)
            }
        }
    }
}
