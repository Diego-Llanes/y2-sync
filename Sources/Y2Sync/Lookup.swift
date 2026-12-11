import AppKit
import CryptoKit

/// Looks albums up on MusicBrainz and the Cover Art Archive. Runs only when the user asks.
/// Sends artist and album names, nothing else. What it finds is only suggested: see `Album.offer`.
enum Lookup {
    /// MusicBrainz wants every request to say which app it is from and where to find its makers.
    static let agent = "Y2Sync/\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.2.0") ( https://github.com/Diego-Llanes/y2-sync )"

    // MARK: What the databases send
    struct Search: Decodable { var releases: [Release]? }
    struct Release: Decodable {
        var id: String, title: String
        var credit: [Credit]?, group: Group?, media: [Medium]?
        var status: String?, trackCount: Int?
        enum CodingKeys: String, CodingKey {
            case id, title, media, status, credit = "artist-credit", group = "release-group", trackCount = "track-count"
        }
    }
    struct Credit: Decodable { var name: String }
    struct Group: Decodable {
        var id: String, date: String?, genres: [Genre]?
        enum CodingKeys: String, CodingKey { case id, genres, date = "first-release-date" }
    }
    struct Genre: Decodable { var name: String, count: Int? }
    struct Medium: Decodable { var position: Int?, tracks: [Song]? }
    struct Song: Decodable {
        var position: Int?, title: String, length: Int?, credit: [Credit]?
        enum CodingKeys: String, CodingKey { case position, title, length, credit = "artist-credit" }
    }
    struct Match { let release: Release; let score: Double }
    struct Cover { let data: Data; let image: NSImage }

    // MARK: Asking
    /// Fills in what it can for one album. `covers`: also look for pictures.
    @MainActor static func run(_ a: Album, covers: Bool) async throws {
        let found = try await matches(artist: a.lookupArtist, title: a.title, songs: a.tracks.count)
        guard let best = found.first else { a.lookupNote = "No match found online"; return }
        let group = try await best.release.group.flatMap { try url("/release-group/\($0.id)", ["inc": "genres"]) }
            .asyncMap { try await get($0, slow: true) }.flatMap { $0 }.map { try JSONDecoder().decode(Group.self, from: $0) }
        var full: Release?
        if a.needsSongList, let d = try await get(try url("/release/\(best.release.id)", ["inc": "recordings+artist-credits"]), slow: true) {
            full = try JSONDecoder().decode(Release.self, from: d)
        }
        a.offer(best, group: group, songs: full)
        if covers {
            let pics = try await pictures(found)
            if !pics.isEmpty { a.foundCovers = pics; a.coverPick = 0; a.coverTicked = !a.hasArt && best.score >= sure }
        }
        a.lookupNote = a.hasOnlineFixes ? nil : "Nothing new found online"
    }

    /// At or above this, what is missing comes ticked.
    static let sure = 0.85

    /// Releases that look like this album, best first.
    static func matches(artist: String, title: String, songs: Int) async throws -> [Match] {
        var tries = [title], short = base(title)
        if short.isEmpty { short = title }
        if short != title { tries.append(short) }
        for t in tries {
            let q = "release:\(quoted(t)) AND artist:\(quoted(artist))"
            guard let d = try await get(try url("/release", ["query": q, "limit": "50"]), slow: true) else { continue }
            let list = try JSONDecoder().decode(Search.self, from: d).releases ?? []
            let good = list.compactMap { r -> Match? in
                let s = score(r, artist: artist, title: title, songs: songs)
                return s > 0 ? Match(release: r, score: s) : nil
            }
            // The list comes sorted by MusicBrainz's own score; keep that order between equals.
            let sorted = good.enumerated().sorted { ($1.element.score, $0.offset) < ($0.element.score, $1.offset) }.map(\.element)
            if !sorted.isEmpty { return sorted }
        }
        return []
    }

    /// 0...1. 0 when the name or the artist is not close.
    static func score(_ r: Release, artist: String, title: String, songs: Int) -> Double {
        let t = alike(r.title, title)
        let names = (r.credit ?? []).map(\.name)
        let who = max(names.map { alike($0, artist) }.max() ?? 0, alike(names.joined(separator: " "), artist))
        guard t >= 0.6, who >= 0.8 else { return 0 }
        let n = r.trackCount ?? 0
        let fit = n == 0 || songs == 0 ? 0.5 : max(0, 1 - Double(abs(n - songs)) / Double(max(n, songs)))
        return 0.5 * t + 0.3 * who + 0.18 * fit + (r.status == "Official" ? 0.02 : 0)
    }

    /// How close two names are, 0...1.
    static func alike(_ a: String, _ b: String) -> Double {
        func key(_ s: String) -> String { let p = plain(s); return p.isEmpty ? s.lowercased() : p }
        if key(a) == key(b) { return 1 }
        if !base(a).isEmpty, key(base(a)) == key(base(b)) { return 0.85 } // same but for "(Deluxe)"
        func words(_ s: String) -> Set<String> { Set(s.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty && $0 != "the" }.map(plain)) }
        let x = words(a), y = words(b)
        guard !x.isEmpty, !y.isEmpty else { return 0 }
        return 0.95 * Double(x.intersection(y).count) / Double(x.union(y).count)
    }
    /// The name without "(Deluxe Edition)" and the like.
    static func base(_ s: String) -> String {
        s.replacingOccurrences(of: #"\s*[\(\[][^\)\]]*[\)\]]"#, with: "", options: .regularExpression).trimmingCharacters(in: .whitespaces)
    }

    /// Up to four different pictures.
    private static func pictures(_ found: [Match]) async throws -> [Cover] {
        let close = found.filter { $0.score >= found[0].score - 0.2 }
        var paths: [String] = [], groups = Set<String>()
        for m in close { if let g = m.release.group?.id, groups.count < 2, groups.insert(g).inserted { paths.append("release-group/\(g)") } }
        paths += close.prefix(5).map { "release/\($0.release.id)" }
        var out: [Cover] = [], seen = Set<Data>()
        for p in paths where out.count < 4 {
            // A missing or broken picture is no reason to stop.
            guard let d = try? await get(URL(string: "https://coverartarchive.org/\(p)/front-1200")!, slow: false) else { continue }
            guard seen.insert(Data(SHA256.hash(data: d))).inserted, let img = NSImage(data: d) else { continue }
            out.append(Cover(data: d, image: img.scaled(to: 240)))
        }
        return out
    }

    // MARK: The network
    private static func quoted(_ s: String) -> String {
        "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }
    private static func url(_ path: String, _ q: [String: String]) throws -> URL {
        var c = URLComponents(string: "https://musicbrainz.org/ws/2" + path)!
        c.queryItems = (q.merging(["fmt": "json"]) { a, _ in a }).sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        // In `inc`, "+" means "and". Anywhere else it is a plus sign, as in a title.
        if q["inc"] == nil { c.percentEncodedQuery = c.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B") }
        guard let u = c.url else { throw SyncError("That name can't be looked up.") }
        return u
    }

    @MainActor private static var nextTurn = Date.distantPast
    /// MusicBrainz allows one request a second.
    @MainActor private static func waitTurn() async throws {
        let wait = nextTurn.timeIntervalSinceNow
        if wait > 0 { try await Task.sleep(for: .seconds(wait)) }
        nextTurn = Date().addingTimeInterval(1.1)
    }

    /// The page, or nil when there is none. Remembers answers for 30 days.
    private static func get(_ u: URL, slow: Bool) async throws -> Data? {
        let fm = FileManager.default
        let dir = fm.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("Y2Sync/lookup", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = dir.appendingPathComponent(SHA256.hash(data: Data(u.absoluteString.utf8)).map { String(format: "%02x", $0) }.joined())
        if let when = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate,
           when.timeIntervalSinceNow > -30 * 86400, let d = try? Data(contentsOf: file) { return d }
        var req = URLRequest(url: u, timeoutInterval: 30)
        req.setValue(agent, forHTTPHeaderField: "User-Agent")
        for attempt in 0..<4 {
            if slow { try await waitTurn() }
            let (d, resp) = try await URLSession.shared.data(for: req)
            switch (resp as? HTTPURLResponse)?.statusCode ?? 0 {
            case 200: try? d.write(to: file); return d
            case 404: return nil
            case 429 where attempt < 3, 500...599 where attempt < 3: try await Task.sleep(for: .seconds(2 + 2 * Double(attempt)))
            case let c: throw SyncError("\(u.host ?? "The database") did not answer (\(c)). Try again later.")
            }
        }
        return nil
    }
}

private extension Optional {
    func asyncMap<T>(_ f: (Wrapped) async throws -> T) async rethrows -> T? {
        if let w = self { try await f(w) } else { nil }
    }
}

// MARK: - Albums

extension Track {
    /// A title that says nothing, such as "Track 01".
    var noTitle: Bool { Track.empty(value(.title), #"^(track|audio ?track|pista|piste|titel|untitled|unknown( title)?)[ _#-]*\d*$"#) }
    var noArtist: Bool { Track.empty(value(.artist), #"^(unknown|unknown artist|no artist|<unknown>)$"#) }
    var noAlbum: Bool { Track.empty(value(.album), #"^(unknown|unknown album|no album|<unknown>)$"#) }
    var noGenre: Bool { Track.empty(value(.genre), #"^(unknown|other|genre|misc|<unknown>)$"#) }
    var noNumber: Bool { (Int(value(.track).split(separator: "/").first ?? "") ?? 0) == 0 }
    /// No year, or one that can't be right.
    var noYear: Bool {
        guard let y = Int(value(.date).prefix(4)) else { return true }
        return y < 1900 || y > Calendar.current.component(.year, from: Date()) + 1
    }
    private static func empty(_ s: String, _ junk: String) -> Bool {
        let s = s.trimmingCharacters(in: .whitespaces)
        return s.isEmpty || s.range(of: junk, options: [.regularExpression, .caseInsensitive]) != nil
    }
    /// Number in the tag, or at the front of the file name.
    fileprivate var place: Int {
        if tags.trackNumber > 0 { return tags.trackNumber }
        return (Int(fileName.prefix { $0.isNumber }) ?? 0) % 100
    }
}

extension Album {
    /// What is missing or looks wrong. Worked out on this Mac, without going online.
    var gaps: [String] {
        func gap(_ what: String, _ test: (Track) -> Bool) -> String? {
            let n = tracks.filter(test).count
            return n == 0 ? nil : n == tracks.count ? "No \(what)" : "No \(what) on \(count(n, "song"))"
        }
        return [hasArt ? nil : "No cover", gap("album name") { $0.noAlbum }, gap("artist") { $0.noArtist }, gap("title") { $0.noTitle },
                gap("track number") { $0.noNumber }, gap("year") { $0.noYear }, gap("genre") { $0.noGenre }].compactMap { $0 }
    }
    /// The artist to search for; from the folder's name ("Artist - Album") if there is no tag.
    var lookupArtist: String {
        let a = Rules.splitArtists(artist).first ?? ""
        if !a.isEmpty, tracks.first.map({ !$0.noArtist || !$0.value(.albumArtist).isEmpty }) ?? false { return a }
        let parts = folder.lastPathComponent.components(separatedBy: " - ")
        return parts.count > 1 ? parts[0].trimmingCharacters(in: .whitespaces) : ""
    }
    var canLookUp: Bool { !lookupArtist.isEmpty && !(tracks.first.map { $0.noAlbum && !$0.value(.album).isEmpty } ?? true) }
    /// Needs the release's song list, not just its name.
    var needsSongList: Bool { tracks.contains { $0.noTitle || $0.noArtist || $0.noNumber } }

    var coverPending: Bool { !foundCovers.isEmpty && droppedArt == nil }
    var hasOnlineFixes: Bool { coverPending || tracks.contains { $0.fixes.contains { $0.online && !$0.applied } } }
    /// Drops what was found online and not used.
    func forgetOnline() {
        foundCovers = []; lookupNote = nil
        for t in tracks { t.fixes.removeAll { $0.online && !$0.applied } }
    }

    /// Turns a match into suggestions. Fills gaps; for what is already there it only offers another year or genre, unticked.
    func offer(_ m: Lookup.Match, group: Lookup.Group?, songs: Lookup.Release?) {
        for t in tracks { t.fixes.removeAll { $0.online && !$0.applied } }
        let sure = m.score >= Lookup.sure
        let why = "MusicBrainz: \(m.release.title), \(Int(m.score * 100))% match"
        func add(_ t: Track, _ f: Field, _ new: String, _ on: Bool) {
            let new = Rules.cleanQuotes(new.trimmingCharacters(in: .whitespaces))
            guard !new.isEmpty, new != t.value(f) else { return }
            // Other suggestions for this field stay, unless they only guess from the file's name.
            let others = t.fixes.filter { $0.field == f }
            if others.contains(where: { $0.applied || !$0.old.isEmpty }) { return }
            t.fixes.removeAll { $0.field == f }
            t.fixes.append(Fix(field: f, old: t.tags.joined(f), new: new, reason: why, enabled: on, online: true))
        }
        let names = (m.release.credit ?? []).map { Rules.cleanQuotes($0.name) }.joined(separator: ";")
        let year = String((group?.date ?? "").prefix(4))
        let genre = (group?.genres ?? []).sorted { (-($0.count ?? 0), $0.name) < (-($1.count ?? 0), $1.name) }
            .prefix(2).map { $0.name.capitalized }.joined(separator: ";")
        for t in tracks {
            if t.noAlbum { add(t, .album, m.release.title, sure) }
            if t.noArtist, songs == nil { add(t, .artist, names, sure) }
            if year.count == 4, t.value(.date).prefix(4) != year { add(t, .date, year, sure && t.noYear) }
            if t.noGenre { add(t, .genre, genre, false) } // people's votes, often odd: never ticked
        }
        // Song names only when the release has just as many songs as the album here.
        let media = (songs?.media ?? []).sorted { ($0.position ?? 0) < ($1.position ?? 0) }
        let all = media.flatMap { md in (md.tracks ?? []).map { (disc: md.position ?? 1, song: $0) } }
        for t in tracks {
            func artist(_ s: Lookup.Song) -> String { let c = (s.credit ?? []).map { Rules.cleanQuotes($0.name) }.joined(separator: ";"); return c.isEmpty ? names : c }
            if !t.noTitle, let hit = all.first(where: { plain($0.song.title) == plain(t.value(.title)) && (t.tags.discNumber == 0 || t.tags.discNumber == $0.disc) }) {
                if t.noNumber { add(t, .track, "\(hit.song.position ?? 0)", sure && (hit.song.position ?? 0) > 0) }
                if t.noArtist { add(t, .artist, artist(hit.song), sure) }
            } else if all.count == tracks.count, t.place > 0 {
                let disc = t.tags.discNumber
                let hit = disc > 0 || media.count == 1 ? all.first { $0.disc == max(disc, 1) && $0.song.position == t.place }
                    : t.place <= all.count ? all[t.place - 1] : nil
                guard let hit else { continue }
                // Wrong edition: the songs are not as long.
                if t.tags.seconds > 0, let ms = hit.song.length, abs(ms / 1000 - t.tags.seconds) > 10 { continue }
                if t.noTitle { add(t, .title, hit.song.title, sure) }
                if t.noArtist { add(t, .artist, artist(hit.song), sure) }
            }
        }
    }
}
