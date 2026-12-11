import Foundation
import AppKit
import Observation

struct Fix: Identifiable, Hashable {
    let id = UUID()
    let field: Field
    let old: String
    let new: String
    let reason: String
    /// Ticked in the review list (default on).
    var enabled = true
    /// Accepted with "Apply". Only applied fixes show in previews and are sent.
    var applied = false
    /// Found by an online lookup.
    var online = false
}

@Observable
final class Track: Identifiable {
    let id = UUID()
    let url: URL
    let size: Int64
    var tags: TagSet
    var fixes: [Fix] = []
    /// Set when this track lives on the Y2 (url is then its sparse mirror).
    var remote: Remote?
    /// Changes just written to the Y2 (the sparse mirror is not rewritten).
    var savedRemote: [Field: String] = [:]
    /// The same song shows up twice in its album.
    var repeated = false
    /// Edit made by hand; saved like any applied fix.
    static let byHand = "Your edit"
    func edit(_ f: Field, _ v: String) {
        let v = v.trimmingCharacters(in: .whitespaces)
        guard v != value(f) else { return }
        fixes.removeAll { $0.field == f }
        if v != tags.joined(f) { fixes.append(Fix(field: f, old: tags.joined(f), new: v, reason: Track.byHand, applied: true)) }
    }

    init(url: URL, size: Int64, tags: TagSet) { self.url = url; self.size = size; self.tags = tags }

    var fileName: String { url.lastPathComponent }
    /// Value after applied fixes.
    func value(_ f: Field) -> String {
        fixes.last(where: { $0.field == f && $0.applied })?.new ?? tags.joined(f)
    }
    var enabledChanges: [Field: String] {
        var c: [Field: String] = [:]
        for fx in fixes where fx.applied { c[fx.field] = fx.new }
        return c
    }
}

enum DeviceMatch: Equatable { case none, same(String, missing: Int), maybe(String) }

@Observable
final class Album: Identifiable {
    let id = UUID()
    let folder: URL
    var tracks: [Track]
    var sidecarArt: URL?
    var droppedArt: URL?
    var artError: String?
    /// Pictures found online, the one picked, and whether to use it.
    var foundCovers: [Lookup.Cover] = []
    var coverPick = 0
    var coverTicked = true
    /// How the last online lookup went, if it found nothing.
    var lookupNote: String?
    var warnings: [String] = []
    var include = true
    /// Folder on the SD card, for albums read from the Y2.
    var remoteFolder: String? { tracks.first?.remote.map { ($0.path as NSString).deletingLastPathComponent } }
    var deviceMatch: DeviceMatch = .none
    var thumbnail: NSImage?
    /// Other albums on the Y2 that hold the same songs.
    var copies: [Album.ID] = []
    var allOnDevice: Bool { if case .same(_, 0) = deviceMatch { true } else { false } }
    /// Where a sync puts it: the folder it is already in, or a new one.
    var targetFolder: String { if case .same(let f, _) = deviceMatch { f } else { destinationFolder } }
    /// "FLAC" or "FLAC, MP3"
    var formats: String { Set(tracks.map { $0.url.pathExtension.uppercased() }).sorted().joined(separator: ", ") }

    init(folder: URL, tracks: [Track]) { self.folder = folder; self.tracks = tracks }

    var title: String {
        let t = tracks.first?.value(.album) ?? ""
        return t.isEmpty ? folder.lastPathComponent : t
    }
    var artist: String {
        let a = tracks.first?.value(.albumArtist) ?? ""
        return a.isEmpty ? (tracks.first?.value(.artist) ?? "") : a
    }
    var year: String { String((tracks.first?.value(.date) ?? "").prefix(4)) }
    var genres: String { tracks.first?.value(.genre) ?? "" }
    var size: Int64 { tracks.reduce(0) { $0 + $1.size } + (artFile.flatMap { fileSize($0) } ?? 0) }
    var appliedCount: Int { tracks.reduce(0) { $0 + $1.fixes.filter(\.applied).count } }
    var pendingCount: Int { tracks.reduce(0) { $0 + $1.fixes.filter { !$0.applied }.count } + (coverPending ? 1 : 0) }
    var checkedPendingCount: Int { tracks.reduce(0) { $0 + $1.fixes.filter { !$0.applied && $0.enabled }.count } + (coverPending && coverTicked ? 1 : 0) }

    /// Accepts every ticked suggestion.
    func applyChecked() {
        for t in tracks { for i in t.fixes.indices where t.fixes[i].enabled { t.fixes[i].applied = true } }
        if coverPending, coverTicked { setDroppedArt(ArtDrop.save(foundCovers[coverPick].data)) }
        warnings = Rules.warnings(self)
    }
    /// Puts every applied fix back to a suggestion, and the old cover back.
    func undoApplied() {
        if droppedArt != nil { droppedArt = nil; thumbnail = nil; loadThumbnail() }
        for t in tracks { for i in t.fixes.indices { t.fixes[i].applied = false } }
        warnings = Rules.warnings(self)
    }
    var hasArt: Bool { artFile != nil || tracks.contains { $0.tags.hasEmbeddedArt } }
    /// The image file to copy beside the tracks, if any.
    var artFile: URL? { droppedArt ?? sidecarArt }

    /// Destination folder on the SD card, under Music.
    var destinationFolder: String {
        let name = artist.isEmpty ? title : "\(artist) - \(title)"
        return sanitize(name)
    }

    func loadThumbnail() {
        if thumbnail != nil { return }
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            var img: NSImage?
            if let f = artFile { img = NSImage(contentsOf: f) }
            if img == nil, let t = tracks.first(where: { $0.tags.hasEmbeddedArt }), let d = TagIO.embeddedArt(t.url) { img = NSImage(data: d) }
            let small = img.map { $0.scaled(to: 360) }
            DispatchQueue.main.async { self.thumbnail = small }
        }
    }
}

func fileSize(_ u: URL) -> Int64? { (try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) }

/// FAT and MTP safe name.
func sanitize(_ s: String) -> String {
    let bad = CharacterSet(charactersIn: "/\\:*?\"<>|").union(.controlCharacters)
    var out = String(s.precomposedStringWithCanonicalMapping.unicodeScalars.map { bad.contains($0) ? "_" : Character($0) })
    out = out.trimmingCharacters(in: .whitespaces)
    while out.hasSuffix(".") { out.removeLast() }
    return out.isEmpty ? "Unknown" : String(out.prefix(120))
}

extension NSImage {
    func scaled(to side: CGFloat) -> NSImage {
        let img = NSImage(size: NSSize(width: side, height: side))
        img.lockFocus()
        NSGraphicsContext.current?.imageInterpolation = .high
        let s = size, scale = max(side / max(s.width, 1), side / max(s.height, 1))
        let w = s.width * scale, h = s.height * scale
        draw(in: NSRect(x: (side - w) / 2, y: (side - h) / 2, width: w, height: h))
        img.unlockFocus()
        return img
    }
}

// MARK: - Scanning

enum Scanner {
    static let audioExts: Set<String> = ["mp3", "flac", "m4a", "aac", "ogg", "opus", "wav", "aiff", "aif", "wma", "alac"]
    static let artStems = ["cover", "folder", "front", "album", "albumart", "artwork"]
    static let artExts = ["jpg", "jpeg", "png", "webp"]

    /// Walks root, groups tracks by (folder, album tag), then proposes fixes.
    static func scan(_ root: URL, progress: @escaping (Int) -> Void) -> [Album] {
        let fm = FileManager.default
        var byFolder: [URL: [Track]] = [:]
        var images: [URL: [URL]] = [:]
        var n = 0
        let e = fm.enumerator(at: root, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey], options: [.skipsHiddenFiles])
        while let u = e?.nextObject() as? URL {
            let name = u.lastPathComponent
            if name.hasPrefix("._") { continue }
            let ext = u.pathExtension.lowercased()
            let dir = u.deletingLastPathComponent()
            if artExts.contains(ext) { images[dir, default: []].append(u); continue }
            guard audioExts.contains(ext), let tags = TagIO.read(u) else { continue }
            byFolder[dir, default: []].append(Track(url: u, size: fileSize(u) ?? 0, tags: tags))
            n += 1
            if n % 25 == 0 { progress(n) }
        }
        progress(n)

        var albums: [Album] = []
        for (dir, tracks) in byFolder {
            let groups = Dictionary(grouping: tracks) { $0.tags.first(.album).lowercased() }
            for (_, ts) in groups {
                let sorted = ts.sorted { ($0.tags.discNumber, $0.tags.trackNumber, $0.fileName) < ($1.tags.discNumber, $1.tags.trackNumber, $1.fileName) }
                let a = Album(folder: dir, tracks: sorted)
                a.sidecarArt = pickArt(images[dir] ?? [], albumName: a.title)
                Rules.apply(to: a)
                albums.append(a)
            }
        }
        return albums.sorted { ($0.artist.lowercased(), $0.title.lowercased()) < ($1.artist.lowercased(), $1.title.lowercased()) }
    }

    /// Same priority Reborn uses: cover, folder, front, album, albumart, artwork, then "<album>.*".
    static func pickArt(_ files: [URL], albumName: String) -> URL? {
        let byStem = Dictionary(files.map { ($0.deletingPathExtension().lastPathComponent.lowercased(), $0) }, uniquingKeysWith: { a, _ in a })
        for s in artStems { if let u = byStem[s] { return u } }
        if let u = byStem[albumName.lowercased()] { return u }
        return files.count == 1 ? files[0] : nil
    }
}

// MARK: - Fix rules

enum Rules {
    /// Names that contain "/" but are one artist.
    static let slashNames: Set<String> = ["ac/dc", "his name is alive/hnia", "dead/alive"]

    static func apply(to album: Album) {
        for t in album.tracks { t.fixes = trackFixes(t) }
        albumArtistFixes(album)
        album.warnings = warnings(album)
    }

    static let featRegex = try! NSRegularExpression(pattern: #"\s+(?:featuring|feat\.?|ft\.?)\s+"#, options: [.caseInsensitive])

    static func splitArtists(_ s: String) -> [String] {
        if slashNames.contains(s.lowercased()) { return [s] }
        var parts: [String] = []
        for piece in s.components(separatedBy: CharacterSet(charactersIn: "/;")) {
            // "Main feat. A, B & C": the guest list after "feat." is always several people.
            let ns = piece as NSString
            if let m = featRegex.firstMatch(in: piece, range: NSRange(location: 0, length: ns.length)) {
                parts.append(ns.substring(to: m.range.location))
                let guests = ns.substring(from: m.range.location + m.range.length)
                    .replacingOccurrences(of: " & ", with: ",").replacingOccurrences(of: " and ", with: ",")
                parts += guests.components(separatedBy: ",")
            } else {
                parts.append(piece)
            }
        }
        return parts.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// "SZA & Don Toliver" on an album by SZA is two artists. Only splits when the
    /// album artist comes first, so "Simon & Garfunkel" stays whole. "& The Wailers" is a band.
    static func splitGuests(_ s: String, after lead: String) -> [String] {
        guard !lead.isEmpty else { return [s] }
        for sep in [" & ", " and ", " x ", " with ", ", "] {
            guard let r = s.range(of: lead + sep, options: [.anchored, .caseInsensitive]) else { continue }
            let rest = String(s[r.upperBound...])
            if ["the ", "his ", "her "].contains(where: { rest.lowercased().hasPrefix($0) }) { return [s] }
            let guests = rest.replacingOccurrences(of: " & ", with: ",").components(separatedBy: ",")
                .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            return [lead] + guests
        }
        return [s]
    }

    static func cleanQuotes(_ s: String) -> String {
        s.replacingOccurrences(of: "\u{2019}", with: "'").replacingOccurrences(of: "\u{2018}", with: "'")
    }

    static func trackFixes(_ t: Track) -> [Fix] {
        var out: [Fix] = []
        let tags = t.tags

        // Artist: one entry per person, joined with ";" (Reborn splits on ";").
        let rawArtists = tags.values[.artist] ?? []
        if !rawArtists.isEmpty {
            let old = rawArtists.count > 1 ? rawArtists.joined(separator: " | ") : rawArtists[0]
            let lead = cleanQuotes(tags.joined(.albumArtist))
            let parts = rawArtists.flatMap(splitArtists).map(cleanQuotes).flatMap { splitGuests($0, after: lead) }
            var seen = Set<String>(); let uniq = parts.filter { seen.insert($0.lowercased()).inserted }
            let new = uniq.joined(separator: ";")
            if new != rawArtists.joined(separator: ";") || rawArtists.count > 1 {
                let why = rawArtists.count > 1 ? "Reborn only reads the first of several artist values"
                    : (uniq.count > 1 ? "Split co-artists so each gets their own entry" : "Use a plain apostrophe so the name matches other tracks")
                out.append(Fix(field: .artist, old: old, new: new, reason: why))
            }
        }

        // Album artist: plain apostrophes.
        let aa = tags.joined(.albumArtist)
        if aa != cleanQuotes(aa) {
            out.append(Fix(field: .albumArtist, old: aa, new: cleanQuotes(aa), reason: "Use a plain apostrophe so the name matches other tracks"))
        }

        // Genre: Reborn splits "/" and ";" but not ","; also drop years and format junk.
        let g = tags.joined(.genre)
        let junk: Set<String> = ["lp", "ep", "album", "single", "cd", "vinyl", "flac", "mp3", "web", "other", "unknown", "genre"]
        let parts = g.components(separatedBy: CharacterSet(charactersIn: ",;"))
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let kept = parts.filter { p in !(p.allSatisfy(\.isNumber) || junk.contains(p.lowercased())) }
        let newGenre = kept.joined(separator: ";")
        if !g.isEmpty, newGenre != g {
            let why = kept.count < parts.count ? "Drop years and format words; split on commas" : "Reborn does not split genres on commas"
            out.append(Fix(field: .genre, old: g, new: newGenre, reason: why))
        }

        // Title and track number from the file name when missing.
        let stem = t.url.deletingPathExtension().lastPathComponent
        let lead = stem.prefix { $0.isNumber }
        if tags.first(.title).isEmpty {
            var title = String(stem.dropFirst(lead.count)).trimmingCharacters(in: CharacterSet(charactersIn: " -._"))
            if title.isEmpty { title = stem }
            out.append(Fix(field: .title, old: "", new: title, reason: "No title tag; taken from the file name"))
        }
        if tags.trackNumber == 0, let n = Int(lead), n > 0, n < 200 {
            out.append(Fix(field: .track, old: tags.first(.track), new: String(n % 100 == n ? n : n % 100), reason: "No track number; taken from the file name"))
        }
        // "SZA - SOS Deluxe" by SZA: drop the name in front.
        let album = tags.first(.album)
        if !aa.isEmpty, let r = album.range(of: aa + " - ", options: [.anchored, .caseInsensitive]), r.upperBound < album.endIndex {
            out.append(Fix(field: .album, old: album, new: String(album[r.upperBound...]), reason: "The artist's name is stuck to the front of the album"))
        }
        if tags.first(.album).isEmpty {
            out.append(Fix(field: .album, old: "", new: t.url.deletingLastPathComponent().lastPathComponent, reason: "No album tag; taken from the folder name"))
        }
        return out
    }

    /// One album artist for every track, so Reborn shows one album, not several.
    static func albumArtistFixes(_ a: Album) {
        let current = a.tracks.map { $0.value(.albumArtist) }
        let nonEmpty = current.filter { !$0.isEmpty }
        var target: String
        if !nonEmpty.isEmpty {
            target = mode(nonEmpty)
            if Set(current).count == 1 { return } // all set and equal
        } else {
            let primaries = a.tracks.map { splitArtists($0.value(.artist)).first ?? "" }.filter { !$0.isEmpty }
            guard !primaries.isEmpty else { return }
            let top = mode(primaries)
            let share = Double(primaries.filter { $0 == top }.count) / Double(a.tracks.count)
            target = share >= 0.5 ? top : "Various Artists"
        }
        for t in a.tracks where t.value(.albumArtist) != target {
            let old = t.value(.albumArtist)
            t.fixes.removeAll { $0.field == .albumArtist }
            t.fixes.append(Fix(field: .albumArtist, old: old, new: target,
                               reason: old.isEmpty ? "No album artist; this keeps the album in one piece" : "Album artist differs from the rest of the album"))
        }
    }

    static func warnings(_ a: Album) -> [String] {
        var w: [String] = []
        if !a.hasArt { w.append("No cover art. Drop an image on the album to add one.") }
        else if a.artFile == nil, a.tracks.contains(where: { !$0.tags.hasEmbeddedArt }) {
            w.append("Some tracks have no embedded cover.")
        }
        let nums = a.tracks.map { $0.tags.discNumber * 1000 + $0.tags.trackNumber }.filter { $0 % 1000 > 0 }
        if Set(nums).count != nums.count { w.append("Two tracks share a track number.") }
        return w
    }

    static func mode(_ xs: [String]) -> String {
        var counts: [String: Int] = [:]
        for x in xs { counts[x, default: 0] += 1 }
        var best = xs[0], bestN = 0
        for (k, n) in counts where n > bestN || (n == bestN && k < best) { best = k; bestN = n }
        return best
    }
}

// MARK: - Duplicates

enum Dupes {
    static func find(_ albums: [Album]) {
        var keys: [Album.ID: Set<String>] = [:]
        for a in albums {
            a.copies = []
            var seen: [String: Track] = [:]
            for t in a.tracks {
                t.repeated = false
                let k = plain(t.value(.title).isEmpty ? t.fileName : t.value(.title)) + "|" + plain(Rules.splitArtists(t.value(.artist)).first ?? "")
                if let other = seen[k] { t.repeated = true; other.repeated = true } else { seen[k] = t }
            }
            keys[a.id] = Set(seen.keys)
        }
        for (i, a) in albums.enumerated() {
            for b in albums[(i + 1)...] {
                let x = keys[a.id]!, y = keys[b.id]!
                let small = min(x.count, y.count), both = x.intersection(y).count
                let sameTitle = plain(a.title) == plain(b.title)
                guard both > 0, sameTitle ? both * 2 >= small : small >= 3 && Double(both) >= 0.6 * Double(small) else { continue }
                a.copies.append(b.id); b.copies.append(a.id)
            }
        }
    }
}
