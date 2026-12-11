import SwiftUI
import AppKit

// MARK: - Grouped fixes (shared by Suggested Fixes, the fix sheet and the incoming list)

struct FixGroup { let key: String; let field: Field; let old: String; let new: String; let reason: String; let count: Int }

extension Album {
    /// Same change on many tracks shows once.
    func groupedFixes(applied: Bool) -> [FixGroup] {
        var order: [String] = []; var map: [String: FixGroup] = [:]
        for t in tracks { for f in t.fixes where f.applied == applied {
            let k = "\(f.field.rawValue)|\(f.old)|\(f.new)"
            if let g = map[k] { map[k] = FixGroup(key: k, field: g.field, old: g.old, new: g.new, reason: g.reason, count: g.count + 1) }
            else { order.append(k); map[k] = FixGroup(key: k, field: f.field, old: f.old, new: f.new, reason: f.reason, count: 1) }
        } }
        return order.compactMap { map[$0] }
    }
    func setTicks(_ on: Bool) { coverTicked = on; for t in tracks { for i in t.fixes.indices where !t.fixes[i].applied { t.fixes[i].enabled = on } } }
}

private func shown(_ s: String) -> String { s.isEmpty ? "(empty)" : s.replacingOccurrences(of: ";", with: ", ") }

/// One change: checkbox, field, old -> new, reason, and how many songs.
struct FixGroupRow: View {
    let group: FixGroup
    let album: Album
    var applied = false

    func matches(_ f: Fix) -> Bool { f.field == group.field && f.old == group.old && f.new == group.new }
    var isOn: Binding<Bool> {
        Binding(get: { album.tracks.contains { $0.fixes.contains { matches($0) && !$0.applied && $0.enabled } } },
                set: { v in for t in album.tracks { for i in t.fixes.indices where matches(t.fixes[i]) && !t.fixes[i].applied { t.fixes[i].enabled = v } } })
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Group {
                if applied { Image(systemName: "checkmark").foregroundStyle(.secondary) }
                else { Toggle("Use this fix", isOn: isOn).labelsHidden().toggleStyle(.checkbox) }
            }.frame(width: 18)
            Text(group.field.label).font(.caption).foregroundStyle(.secondary).frame(width: 84, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(shown(group.old)).foregroundStyle(.secondary).lineLimit(2)
                    Image(systemName: "arrow.right").font(.caption2).foregroundStyle(.secondary)
                    Text(shown(group.new)).foregroundStyle(.primary).lineLimit(2)
                }
                .font(.callout)
                if !group.reason.isEmpty { Text(group.reason).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if group.count > 1 { Text("\(group.count) songs").font(.caption).foregroundStyle(.secondary).monospacedDigit() }
        }
        .padding(.vertical, 2)
        .help("\(group.field.label): \(shown(group.old)) to \(shown(group.new))")
    }
}

/// The list of albums with their fixes. Used for the Y2, for one album, and for a Mac folder.
struct FixesView: View {
    let model: AppModel
    let albums: [Album]
    var title: String?
    var inSheet = false
    @Environment(\.dismiss) private var dismiss

    var onY2: Bool { albums.first?.remoteFolder != nil }
    var ticked: Int { albums.reduce(0) { $0 + $1.checkedPendingCount } }
    var unsavedCount: Int { albums.filter(\.unsaved).count }

    /// Asks to save. In a sheet the sheet goes first: ContentView cannot show an alert while it is up.
    func save(_ list: [Album], applying: Bool) {
        if inSheet {
            dismiss()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { model.askSave(list, applying: applying) }
        } else { model.askSave(list, applying: applying) }
    }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            Divider()
            if albums.isEmpty {
                ContentUnavailableView("All tidy", systemImage: "checkmark.circle", description: Text("There is nothing to fix."))
            } else {
                List {
                    ForEach(albums) { a in FixAlbumSection(model: model, album: a, onY2: onY2, save: { save([a], applying: false) }) }
                }
                .listStyle(.inset)
            }
            Divider()
            footer
        }
    }

    var topBar: some View {
        HStack {
            if let title { Text(title).font(.title3.weight(.semibold)).lineLimit(1) }
            else { Text("Tick the changes you want.").font(.callout).foregroundStyle(.secondary) }
            Spacer()
            Menu("Select") {
                Button("All") { albums.forEach { $0.setTicks(true) } }
                Button("None") { albums.forEach { $0.setTicks(false) } }
                if albums.contains(where: \.hasOnlineFixes) {
                    Divider()
                    Button("Remove Online Suggestions") { albums.forEach { $0.forgetOnline() } }
                }
            }
            .menuStyle(.borderlessButton).fixedSize().disabled(albums.isEmpty)
        }
        .padding(.horizontal, 20).padding(.vertical, 10)
    }

    var summary: String {
        var p = [count(ticked, "fix") + " ticked"]
        if unsavedCount > 0 { p.append("\(count(unsavedCount, "album")) not saved yet") }
        return p.joined(separator: " · ")
    }

    var footer: some View {
        HStack(spacing: 12) {
            Text(summary).font(.callout).foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
            Spacer()
            if inSheet { Button("Close") { dismiss() }.keyboardShortcut(.cancelAction) }
            if onY2 {
                Button("Apply and Save…") { save(albums, applying: true) }
                    .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                    .disabled(!model.idle || !(ticked > 0 || unsavedCount > 0))
                    .help("Apply the ticked fixes and write them to your Y2")
            } else {
                Button("Save to Files…") { save(albums, applying: true) }
                    .disabled(!model.idle || !(ticked > 0 || unsavedCount > 0))
                    .help("Change the files on this Mac")
                Button("Apply") { withAnimation { albums.forEach { $0.applyChecked() } } }
                    .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                    .disabled(ticked == 0)
                    .help("Use the ticked fixes when the songs are added to your Y2")
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 12)
        .background(.bar)
    }
}

private struct FixAlbumSection: View {
    let model: AppModel
    let album: Album
    let onY2: Bool
    let save: () -> Void

    var body: some View {
        let pending = album.groupedFixes(applied: false), applied = album.groupedFixes(applied: true)
        Section {
            if album.coverPending { CoverRow(album: album) }
            ForEach(pending, id: \.key) { g in FixGroupRow(group: g, album: album) }
            ForEach(applied, id: \.key) { g in FixGroupRow(group: g, album: album, applied: true) }
        } header: {
            HStack(spacing: 12) {
                Cover(album: album, corner: 4).frame(width: 44, height: 44)
                VStack(alignment: .leading, spacing: 1) {
                    Text(album.title).font(.headline).lineLimit(1)
                    Text(album.artist).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                Text(status).font(.caption).foregroundStyle(.secondary).monospacedDigit()
                if album.unsaved {
                    Button("Undo") { withAnimation { album.undoApplied() } }.controlSize(.small)
                    if onY2 { Button("Save…", action: save).controlSize(.small).disabled(!model.idle) }
                }
            }
            .textCase(nil).foregroundStyle(.primary)
            .padding(.top, 8).padding(.bottom, 4)
        }
    }

    var status: String {
        var p: [String] = []
        if album.pendingCount > 0 { p.append(count(album.pendingCount, "fix")) }
        if album.appliedCount > 0 { p.append("\(album.appliedCount) applied") }
        if album.droppedArt != nil { p.append("new cover") }
        return p.joined(separator: " · ")
    }
}

// MARK: - Pages

struct FixesPage: View {
    @Bindable var model: AppModel
    var body: some View {
        let albums = model.found(model.tidy(.fixes))
        if albums.isEmpty { ContentUnavailableView("All tidy", systemImage: "checkmark.circle", description: Text("Your Y2 has no suggested fixes.")) }
        else { FixesView(model: model, albums: albums) }
    }
}

/// Suggested fixes of one album.
struct FixSheet: View {
    @Bindable var model: AppModel
    var album: Album
    var body: some View {
        FixesView(model: model, albums: [album], title: "Suggested Fixes", inSheet: true)
            .frame(width: 640, height: 520)
    }
}

/// Albums with something missing. Tick some and look them up online; what is found becomes suggested fixes.
struct MissingInfoPage: View {
    @Bindable var model: AppModel
    @State private var off = Set<Album.ID>()

    var body: some View {
        let albums = model.found(model.tidy(.info))
        let chosen = albums.filter { $0.canLookUp && !off.contains($0.id) }
        if albums.isEmpty {
            ContentUnavailableView("Nothing missing", systemImage: "checkmark.circle", description: Text("Every album on your Y2 has a cover and its details."))
        } else {
            VStack(spacing: 0) {
                HStack {
                    Text("Tick the albums to look up, or drop a picture on one to set its cover.").font(.callout).foregroundStyle(.secondary)
                    Spacer()
                    Menu("Select") {
                        Button("All") { off.subtract(albums.map(\.id)) }
                        Button("None") { off.formUnion(albums.map(\.id)) }
                    }
                    .menuStyle(.borderlessButton).fixedSize()
                }
                .padding(.horizontal, 20).padding(.vertical, 10)
                Divider()
                List(albums) { a in
                    MissingInfoRow(model: model, album: a, on: Binding(get: { a.canLookUp && !off.contains(a.id) }, set: { if $0 { off.remove(a.id) } else { off.insert(a.id) } }))
                }
                .listStyle(.inset)
                Divider()
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("\(count(chosen.count, "album")) ticked").font(.callout).foregroundStyle(.secondary).monospacedDigit()
                        Text("Sends artist and album names to MusicBrainz and the Cover Art Archive.").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                    Button("Look Up Online…") { model.askLookup(chosen) }
                        .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction).disabled(!model.idle || chosen.isEmpty)
                        .help("Find what's missing. You choose what to use before anything is saved")
                }
                .padding(.horizontal, 20).padding(.vertical, 12)
                .background(.bar)
            }
        }
    }
}

private struct MissingInfoRow: View {
    let model: AppModel
    let album: Album
    @Binding var on: Bool
    @State private var hover = false

    var line: String {
        var p = album.gaps
        if album.droppedArt != nil { p.append("New cover, not saved yet") }
        if !album.canLookUp { p.append("Needs an artist and album name first") }
        else if let s = album.lookupNote { p.append(s) }
        return p.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: 12) {
            Toggle("Look up \(album.title)", isOn: $on).labelsHidden().toggleStyle(.checkbox).disabled(!album.canLookUp)
            Cover(album: album, corner: 4).frame(width: 44, height: 44)
                .overlay { RoundedRectangle(cornerRadius: 4).strokeBorder(Color.accentColor, lineWidth: hover ? 3 : 0) }
            VStack(alignment: .leading, spacing: 1) {
                Text(album.title).lineLimit(1)
                Text(album.artist).font(.callout).foregroundStyle(.secondary).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(line).font(.callout).foregroundStyle(.secondary).lineLimit(2).multilineTextAlignment(.trailing).help(line)
            if album.hasOnlineFixes { Button("Review…") { model.reviewing = album }.controlSize(.small) }
            else if album.droppedArt != nil { Button("Save…") { model.askSave([album]) }.controlSize(.small).disabled(!model.idle) }
            else { Button("Edit Info…") { model.editing = album }.controlSize(.small).disabled(!model.idle) }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .coverDrop(album, hover: $hover)
        .contextMenu {
            Button("Open") { model.open(album) }
            Button("Look Up Online…") { model.askLookup([album]) }.disabled(!model.idle || !album.canLookUp)
        }
    }
}

/// Covers found online: tick to use one, click to pick which.
private struct CoverRow: View {
    @Bindable var album: Album
    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Toggle("Use this cover", isOn: $album.coverTicked).labelsHidden().toggleStyle(.checkbox).frame(width: 18)
            Text("Cover").font(.caption).foregroundStyle(.secondary).frame(width: 84, alignment: .leading)
            Cover(album: album, corner: 4).frame(width: 72, height: 72)
            Image(systemName: "arrow.right").font(.caption2).foregroundStyle(.secondary)
            ForEach(album.foundCovers.indices, id: \.self) { i in
                Button { album.coverPick = i; album.coverTicked = true } label: {
                    Image(nsImage: album.foundCovers[i].image).resizable().frame(width: 72, height: 72)
                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                        .overlay { RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(Color.accentColor, lineWidth: i == album.coverPick && album.coverTicked ? 3 : 0) }
                }
                .buttonStyle(.plain).help("Use this cover").accessibilityLabel("Cover \(i + 1)")
            }
            Spacer(minLength: 0)
            Text("Cover Art Archive").font(.caption).foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }
}

struct DuplicatesPage: View {
    @Bindable var model: AppModel

    /// Each album with its copies, once.
    var groups: [[Album]] {
        let list = model.found(model.tidy(.duplicates))
        let byID = Dictionary(list.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var seen = Set<Album.ID>(), out: [[Album]] = []
        for a in list where !seen.contains(a.id) {
            var group: [Album] = [], todo = [a]
            while let x = todo.popLast() {
                guard seen.insert(x.id).inserted else { continue }
                group.append(x)
                todo += x.copies.compactMap { byID[$0] }
            }
            out.append(group)
        }
        return out
    }

    var body: some View {
        let groups = groups
        if groups.isEmpty {
            ContentUnavailableView("No duplicates", systemImage: "doc.on.doc", description: Text("Nothing on your Y2 is there twice."))
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    Text("Keep one. FLAC sounds best but takes more room.").font(.callout).foregroundStyle(.secondary)
                    ForEach(groups.indices, id: \.self) { i in groupView(groups[i]) }
                }
                .padding(Style.gap)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    func groupView(_ g: [Album]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text(g[0].title).font(.headline).lineLimit(1)
                Text(g[0].artist).font(.callout).foregroundStyle(.secondary).lineLimit(1)
            }
            if g.count > 1 {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 270, maximum: 380), spacing: 12, alignment: .top)], alignment: .leading, spacing: 12) {
                    ForEach(g) { a in card(a) }
                }
            }
            ForEach(g) { a in
                let twice = a.tracks.filter(\.repeated)
                if !twice.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Songs that are in this album twice").font(.callout.weight(.medium))
                        Text("Want both? Give one a different title.").font(.callout).foregroundStyle(.secondary)
                        ForEach(twice) { t in
                            HStack {
                                Text(t.value(.title).isEmpty ? t.fileName : t.value(.title)).lineLimit(1)
                                Text(t.remote.map { ($0.path as NSString).lastPathComponent } ?? "").font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                                Spacer()
                                Button("Edit Info…") { model.editingSong = t }.controlSize(.small).disabled(!model.idle)
                                Button("Delete…", role: .destructive) { model.askDelete([t]) }.controlSize(.small).disabled(!model.idle)
                            }
                        }
                    }
                }
            }
        }
    }

    func card(_ a: Album) -> some View {
        let bytes = a.tracks.reduce(Int64(0)) { $0 + Int64($1.remote?.size ?? 0) }
        return HStack(alignment: .top, spacing: 12) {
            Cover(album: a).frame(width: 84, height: 84)
            VStack(alignment: .leading, spacing: 3) {
                Text(a.formats).font(.callout.weight(.semibold))
                Text("\(count(a.tracks.count, "song")) · \(fmt(bytes))").font(.callout).foregroundStyle(.secondary).monospacedDigit()
                Text(a.remoteFolder ?? "").font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle).help(a.remoteFolder ?? "")
                Spacer(minLength: 4)
                HStack {
                    Button("Show") { model.open(a) }
                    Button("Delete…", role: .destructive) { model.askDelete(a.tracks) }.disabled(!model.idle)
                }
                .controlSize(.small)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: Style.panel, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Style.panel, style: .continuous).strokeBorder(.primary.opacity(0.08)))
    }
}
