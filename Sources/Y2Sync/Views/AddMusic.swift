import SwiftUI

struct AddMusicPage: View {
    @Bindable var model: AppModel

    var body: some View {
        content
            .safeAreaInset(edge: .bottom, spacing: 0) { if model.incomingRoot != nil, !model.scanningFolder { actionBar } }
            .sheet(isPresented: $model.showIncomingFixes) { IncomingFixesSheet(model: model) }
    }

    @ViewBuilder var content: some View {
        if model.incomingRoot == nil { emptyState }
        else if model.scanningFolder {
            ProgressView { Text("Looking through your music… \(count(model.scanned, "song"))").monospacedDigit() }
        }
        else if model.incoming.isEmpty {
            ContentUnavailableView("No music found", systemImage: "music.note", description: Text("There are no songs in this folder."))
        } else {
            let albums = model.found(model.incoming)
            if albums.isEmpty { ContentUnavailableView.search(text: model.search) }
            else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: Style.tile, maximum: 220), spacing: 20, alignment: .top)], alignment: .leading, spacing: 24) {
                        ForEach(albums) { a in IncomingTile(model: model, album: a) }
                    }
                    .padding(Style.gap)
                }
            }
        }
    }

    var emptyState: some View {
        VStack {
            VStack(spacing: 12) {
                Image(systemName: "plus.square.on.square").font(.system(size: 48, weight: .light)).foregroundStyle(.secondary)
                Text("Drop music here").font(.title2.weight(.semibold))
                Text("Or choose a folder to add to your Y2.").font(.callout).foregroundStyle(.secondary)
                Button("Choose Folder…") { model.choose() }
                    .buttonStyle(.borderedProminent).controlSize(.large).disabled(!model.idle).padding(.top, 8)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(.tertiary, style: StrokeStyle(lineWidth: 2, dash: [8, 6])))
            .frame(maxWidth: 560, maxHeight: 340)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Bottom bar
    /// Ticked albums with something missing.
    var gaps: [Album] { model.chosen.filter { !$0.gaps.isEmpty && $0.canLookUp } }
    var needsReview: Bool { model.incoming.contains { $0.pendingCount > 0 } }
    var songs: Int { model.chosen.reduce(0) { $0 + $1.tracks.count } }

    var actionBar: some View {
        HStack(spacing: 12) {
            if !model.incoming.isEmpty {
                Text("\(count(model.chosen.count, "album")) · \(fmt(model.chosenBytes))")
                    .font(.callout).monospacedDigit().lineLimit(1)
                if !model.chosenFit {
                    Label("Not enough space on your Y2", systemImage: "exclamationmark.triangle.fill")
                        .font(.callout).foregroundStyle(.secondary).symbolRenderingMode(.multicolor).lineLimit(1)
                }
                Menu("Select") {
                    Button("All") { model.incoming.forEach { $0.include = true } }
                    Button("None") { model.incoming.forEach { $0.include = false } }
                    Button("Only New") { model.incoming.forEach { $0.include = !$0.allOnDevice } }
                }
                .menuStyle(.button).fixedSize()
            }
            Menu {
                Button("Look Up Missing Info…") { model.askLookup(gaps) }.disabled(gaps.isEmpty)
                Divider()
                Button("Close Folder") { model.closeFolder() }
            } label: { Label("More", systemImage: "ellipsis") }
                .labelStyle(.iconOnly).menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("More actions").disabled(!model.idle)
            if needsReview { Button("Review Fixes…") { model.showIncomingFixes = true } }
            Spacer(minLength: 8)
            if model.device.state == .ready {
                if !model.incoming.isEmpty {
                    Button("Add to Y2") { model.askSync() }
                        .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                        .disabled(!model.idle || model.chosen.isEmpty || !model.chosenFit)
                }
            } else {
                Text("Connect your Y2 to add music").font(.callout).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 12)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }
}

/// An album of the Mac folder: tick it to add it, click it to open it.
private struct IncomingTile: View {
    let model: AppModel
    let album: Album
    @State private var hover = false

    var match: String? {
        switch album.deviceMatch {
        case .none: nil
        case .same(_, let n): n == 0 ? "On your Y2" : "\(count(n, "song")) to add"
        case .maybe: "May be on your Y2"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Cover(album: album)
                .opacity(album.include ? 1 : 0.6)
                .overlay {
                    RoundedRectangle(cornerRadius: Style.corner, style: .continuous)
                        .strokeBorder(Color.accentColor, lineWidth: hover ? 3 : 0)
                }
                .overlay(alignment: .topTrailing) { check.padding(8) }
                .padding(.bottom, 2)
            Text(album.title).font(.callout.weight(.medium)).lineLimit(1)
            Text(album.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            if let match { Text(match).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
        }
        .contentShape(Rectangle())
        .onTapGesture { model.open(album) }
        .coverDrop(album, hover: $hover)
        .contextMenu {
            Button("Open") { model.open(album) }
            Button("Edit Info…") { model.editing = album }
            Button("Look Up Online…") { model.askLookup([album]) }.disabled(!model.idle || !album.canLookUp)
            if album.pendingCount > 0 { Button("Review Fixes…") { model.reviewing = album } }
            Divider()
            Button(album.include ? "Don't Add" : "Add") { album.include.toggle() }
        }
        .help("\(album.title), \(album.artist)")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(album.title), \(album.artist)")
        .accessibilityAddTraits(.isButton)
    }

    var check: some View {
        Button { album.include.toggle() } label: {
            ZStack {
                Circle().fill(album.include ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.black.opacity(0.3)))
                if album.include { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(.white) }
                else { Circle().strokeBorder(.white.opacity(0.9), lineWidth: 1.5) }
            }
            .frame(width: 22, height: 22)
            .shadow(color: .black.opacity(0.25), radius: 2)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(album.include ? "Don't add this album" : "Add this album")
        .accessibilityLabel(album.include ? "Added. Don't add" : "Not added. Add")
    }
}

/// Suggested fixes of the albums in the Mac folder.
private struct IncomingFixesSheet: View {
    let model: AppModel
    var body: some View {
        FixesView(model: model, albums: model.incoming.filter { $0.pendingCount > 0 || $0.appliedCount > 0 },
                  title: "Suggested Fixes", inSheet: true)
            .frame(width: 640, height: 560)
    }
}
