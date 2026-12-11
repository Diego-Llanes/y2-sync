import AppKit

/// `--demo`: a made-up library and a pretend player, for pictures and trying things out.
/// Nothing is saved, sent or deleted: AppModel and Device check `Demo.on` first.
enum Demo {
    static let on = CommandLine.arguments.contains("--demo")

    static func start(_ m: AppModel) {
        m.device.model = "Y2"
        m.device.totalBytes = 63_000_000_000; m.device.freeBytes = 41_300_000_000
        m.device.state = .ready
        m.library = (0..<12).map { i in
            let a = album("Album \(i + 1)", by: "Artist \(i / 2 + 1)", songs: 10, onY2: true)
            if i == 3 { a.tracks[0].fixes = [Fix(field: .artist, old: "Artist 2 & Guest", new: "Artist 2;Guest", reason: "Split co-artists so each gets their own entry")] }
            return a
        }
        m.library[4].copies = [m.library[5].id]; m.library[5].copies = [m.library[4].id]
        m.incoming = (0..<5).map { album("New \($0 + 1)", by: "Newcomer", songs: 8, onY2: false) }
        m.incomingRoot = URL(fileURLWithPath: "/Music/New")
        m.incoming[1].deviceMatch = .same("x", missing: 0); m.incoming[1].include = false
    }

    static func album(_ title: String, by artist: String, songs: Int, onY2: Bool) -> Album {
        let folder = URL(fileURLWithPath: "/Demo/\(artist) - \(title)")
        let tracks = (1...songs).map { n in
            var t = TagSet()
            t.values = [.title: ["Song \(n)"], .artist: [artist], .albumArtist: [artist], .album: [title], .genre: ["Electronic"], .track: ["\(n)"], .date: ["2021"]]
            t.hasEmbeddedArt = true; t.seconds = 150 + n * 17
            let name = String(format: "%02d Song.flac", n)
            let tr = Track(url: folder.appendingPathComponent(name), size: 24_000_000, tags: t)
            if onY2 { tr.remote = Remote(id: UInt32(n), path: "Music/\(artist) - \(title)/\(name)", size: 24_000_000) }
            return tr
        }
        return Album(folder: folder, tracks: tracks)
    }
}
