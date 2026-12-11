import AppKit

/// `--demo`: a made-up library and a pretend player, for pictures and trying things out.
/// Nothing is saved, sent or deleted: AppModel and Device check `Demo.on` first.
/// Every artist, album and song here is invented. Same result on every run.
enum Demo {
    static let on = CommandLine.arguments.contains("--demo")

    private struct Def {
        var artist: String, title: String, year: Int, genre: String, ext = "flac"
        var songs: String
        var art: DemoArt.Spec?
        /// Guests: song number (1-based) -> guest name.
        var guests: [Int: String] = [:]
    }
    private typealias S = DemoArt.Spec

    private static let onY2: [Def] = [
        Def(artist: "Mara Lindqvist", title: "Slow Weather", year: 2019, genre: "Indie Folk",
            songs: "Kitchen Light|The Long Way Round|Paper Boats|Weather Vane|Half Awake|Tuesday Rain|Salt on the Windowsill|A Quiet Year|Orchard Song|Slow Weather",
            art: S(style: 1, pal: ["#2b2d5b", "#f2a66b", "#f7d08a", "#8a4f6b", "#2a1f3d"])),
        Def(artist: "Mara Lindqvist", title: "Harbor Light", year: 2022, genre: "Dream Pop",
            songs: "Low Tide|Lighthouse Keeper|Fog Signal|Your Name in Chalk|Gulls|Midnight Ferry|Anchor|Open Water|Harbor Light|Blue Hours|Homeward",
            art: S(style: 7, pal: ["#0e1a3a", "#2f4c7a", "#f1ead2", "#16335f", "#0a1630"], text: true), guests: [4: "Hollis Grey"]),
        Def(artist: "Mara Lindqvist", title: "Ten Small Rooms", year: 2024, genre: "Indie Folk",
            songs: "First Room|The Stairwell|Window Seat|Kettle|Borrowed Books|Attic Light|Room for One More|Hallway Echo|Moving Boxes|The Last Room",
            art: S(style: 11, pal: ["#ece4d0", "#4f7552", "#b9774a", "#e3bf68", "#2b2a1f"], text: true)),
        Def(artist: "Paper Lanterns", title: "Lowlight Avenue", year: 2016, genre: "Indie Rock", ext: "mp3",
            songs: "Neon on Wet Pavement|Last Bus Home|Sleepwalking|Corner Store|Late Shift|Streetlight Choir|Rooftops|Cheap Wine, Good Friends|Lowlight|Closing Time|Stay Until Morning",
            art: S(style: 8, pal: ["#f1e6d2", "#e0573b", "#1f5f7a", "#f0b73d", "#23252b"], text: true)),
        Def(artist: "Paper Lanterns", title: "Static Summer", year: 2018, genre: "Indie Rock",
            songs: "Heatwave|Radio Static|Pool Party Ghost|Sunburn|Cassette Days|Backyard Wires|Ice Cream Truck|August|Static Summer|Fireflies|Sleeping Bag",
            art: S(style: 0, pal: ["#f4f0e6", "#e34b36", "#1b3a5c", "#f2b134", "#1a1a1a"], text: true)),
        Def(artist: "Oswin Hale", title: "Smoke Signals", year: 1969, genre: "Jazz",
            songs: "Opening Smoke|Midnight Local|Cool Blue Room|Signal Fire|Brass and Rain|Waltz for Nobody|Slow Burn|Ash and Velvet|After the Set",
            art: S(style: 3, pal: ["#f0e4c8", "#1d4e89", "#d9532b", "#f0e4c8", "#121212"], text: true)),
        Def(artist: "Oswin Hale", title: "Blue Hour Sessions", year: 1974, genre: "Jazz",
            songs: "Prelude in Blue|Twilight Walk|Blue Hour|Quiet Streets|The Long Dusk|Brushwork|Nocturne for Two|Late Edition|Last Call|Epilogue",
            art: S(style: 3, pal: ["#1b2a41", "#e8b04a", "#c8553d", "#1b2a41", "#e9e4d4"], text: true, v: 1)),
        Def(artist: "Arcade Moth", title: "Pixel Rain", year: 2021, genre: "Electronic",
            songs: "Boot Sequence|Pixel Rain|Glass Circuit|Low Battery|Afterimage|Lag|Signal Bloom|Sleep Mode|Dial Tone Dreams|Neon Cache|Reboot",
            art: S(style: 4, pal: ["#150a2e", "#ff5a8a", "#ffd1a0", "#6a2bd1", "#ffffff"]), guests: [3: "Wren Tanaka"]),
        Def(artist: "Arcade Moth", title: "Night Buffer", year: 2023, genre: "Electronic",
            songs: "Loading|Night Buffer|Chrome Horizon|Drive Time|Cold Start|Overclock|Soft Reset|Highway Hologram|Standby|Cursor",
            art: S(style: 12, pal: ["#2a0f4a", "#ff6a9a", "#1a0b33", "#5a2d9c", "#ffd05a"], text: true)),
        Def(artist: "Juno Ferreira", title: "Maré Alta", year: 1971, genre: "Bossa Nova",
            songs: "Maré Alta|Café com Chuva|Praia Vazia|Janela Aberta|Saudade Azul|Dois Violões|Manhã de Sol|Samba de Domingo|Caminho do Mar|Última Canção",
            art: S(style: 13, pal: ["#f3e3c3", "#e8743b", "#2f7f79", "#f2b84b", "#3a2a20"], text: true)),
        Def(artist: "Juno Ferreira", title: "Sol de Inverno", year: 1976, genre: "MPB", ext: "mp3",
            songs: "Sol de Inverno|Vento Sul|Cidade Dormindo|Coração de Vidro|Pé na Estrada|Rua das Flores|Brisa|Amanhecer|Noite Clara|Volta pra Casa",
            art: S(style: 6, pal: ["#f3e1b6", "#e8743b", "#2f7f79", "#000000", "#3a2a20"], v: 1)),
        Def(artist: "Delphine Aubrac", title: "Les Heures Bleues", year: 2015, genre: "Chanson",
            songs: "Les heures bleues|Rue des Peupliers|Petit matin|Valse d'automne|Les mains vides|Un café, deux sucres|Pluie fine|Boulevard désert|Mon étoile|Dernier métro",
            art: S(style: 5, pal: ["#cfdcea", "#1f3a68", "#f2f5f9", "#000000", "#14233f"], text: true, v: 1)),
        Def(artist: "Tomasz Brandt", title: "Glass Weather", year: 2020, genre: "Ambient",
            songs: "Pale Light|Glass Weather|Slow Front|Barometer|Condensation|Overcast|Window Breath|Thaw|Far Rain|Clear Skies|Horizon Hum",
            art: S(style: 9, pal: ["#cfd8e3", "#9fb8d6", "#e9d9c7", "#7e9bb5", "#ffffff"], text: true)),
        Def(artist: "Tomasz Brandt", title: "Salt Flats", year: 2017, genre: "Ambient",
            songs: "Salt Flats|Mirage|White Ground|Dry Lake|Horizon Line|Shimmer|Dust Devil|Long Shadow|Evaporate|Still Water",
            art: S(style: 2, pal: ["#0f3d3e", "#1f6f6a", "#7fb7a4", "#e8d9b5", "#e8d9b5"])),
        Def(artist: "Nia Calloway", title: "Golden Hour Reprise", year: 1978, genre: "Soul",
            songs: "Golden Hour|Honey in My Tea|Slide Into Sunday|Love Don't Wait|Silk and Smoke|Come Home Early|Midnight Sun|Tell Me Slow|Sweet Reprise|Dance Me Down|Closer Now|Take Your Time",
            art: S(style: 1, pal: ["#3b1d2a", "#e8a33d", "#f6d98a", "#c4472f", "#4a1a2a"], v: 1), guests: [4: "Oswin Hale"]),
        Def(artist: "Nia Calloway", title: "Velvet Rules", year: 2013, genre: "R&B",
            songs: "Velvet Rules|Pressure|Lights Off|Own Lane|Slow Motion Lover|Say It Soft|Backseat|Gold Chain|No Rush|Halo",
            art: S(style: 9, pal: ["#2a0f2e", "#c2417a", "#f08a5d", "#5b2a86", "#ffffff"], text: true, v: 1)),
        Def(artist: "Low Tide Radio", title: "Wax Hands", year: 2012, genre: "Surf Rock", ext: "mp3",
            songs: "Wax Hands|Reverb Beach|Sandy Chords|Longboard|Salt Water Taffy|Midnight Surf|Palm Reader|Tidal|Seagull Stomp|Riptide Radio|Kook",
            art: S(style: 11, pal: ["#f6e7c1", "#2e7d5b", "#e0a63a", "#e3694a", "#2a3b2f"], v: 1)),
        Def(artist: "Hollis Grey", title: "Dust Road Hymns", year: 2016, genre: "Country, 2016, LP",
            songs: "Dust Road|Hymn for a Hard Year|Pickup Truck Prayer|Wildflower Fence|Rust and Rain|Back Porch Blues|The Last Mile|Coffee Can Savings|Sunday Fields|Lonesome Radio",
            art: S(style: 5, pal: ["#e0b04e", "#7a3b1d", "#f4e2b0", "#000000", "#2b1a10"], text: true), guests: [2: "Ruth Calder", 4: "Ruth Calder", 7: "Ruth Calder", 9: "Ruth Calder"]),
        Def(artist: "Hollis Grey", title: "Porchlight", year: 2021, genre: "Country",
            songs: "Porchlight|Kitchen Table|Hand-Me-Downs|Small Town Sky|Screen Door|Lemonade Years|Mason Jar|Fireside|Cornfield Waltz|Home by Dark",
            art: S(style: 8, pal: ["#e7dcc8", "#a4472f", "#3c6e71", "#e0a847", "#2b2b2b"], v: 1)),
        Def(artist: "Velvet Meridian", title: "Chrome Heart", year: 1986, genre: "Synthpop",
            songs: "Chrome Heart|Midnight Telephone|Laser Rain|City of Glass|Heartbeat Machine|Dancing in Stereo|Velvet Radar|Neon Promise|Fade to Pink|Last Transmission",
            art: S(style: 13, pal: ["#1a1033", "#ff4f9a", "#4cc9f0", "#ffd166", "#7b5cff"], text: true, v: 1)),
        Def(artist: "Velvet Meridian", title: "Afterglow Protocol", year: 2025, genre: "Synthpop", ext: "mp3",
            songs: "Afterglow|Protocol|Soft Machine|Pink Noise|Loop Me In|Daylight Savings|Satellite Heart|Skin Deep Static|Replay|Hold the Signal",
            art: S(style: 4, pal: ["#0b1d3a", "#00a8b5", "#ffe29a", "#ff5d8f", "#ffffff"], text: true)),
        Def(artist: "Anouk Verhoeven", title: "Rain Études", year: 2018, genre: "Classical",
            songs: "Rain Étude I|Rain Étude II|Rain Étude III|Rain Étude IV|Rain Étude V|Interlude|Rain Étude VI|Rain Étude VII|Rain Étude VIII|Coda",
            art: S(style: 5, pal: ["#f1ede4", "#b8452f", "#e7c26a", "#000000", "#1a1a1a"], text: true)),
        Def(artist: "Marrow Brothers", title: "Hard Rain Boogie", year: 1973, genre: "Blues Rock",
            songs: "Hard Rain Boogie|Mud Slide Mama|Eleven Miles of Trouble|Whiskey Sunrise|Gravel Voice|Two-Lane Blacktop|Cold Iron Heart|Roadhouse Shuffle|Bad Luck Charm|Smoke 'Em If You Got 'Em",
            art: S(style: 10, pal: ["#eee7d6", "#d6331f", "#000000", "#000000", "#111111"], text: true)),
        Def(artist: "Sable Orchard", title: "Long Division", year: 2014, genre: "Post-Rock",
            songs: "Remainder|Long Division|Carry the One|Prime|Denominator|Fraction of a Sky|Quotient|Rounding Error|Zero Sum|Infinite Decimal",
            art: nil),
        Def(artist: "Dax Moreno", title: "Calle Cobre", year: 2019, genre: "Latin",
            songs: "Calle Cobre|Fuego Lento|Noche de Verano|Ritmo Eléctrico|Tres Pasos|Luna Roja|Baila Conmigo|Cobre|Madrugada|Última Ronda",
            art: S(style: 0, pal: ["#ffd23f", "#e2362b", "#1e5aa8", "#fff4d6", "#141414"], text: true, v: 1)),
        Def(artist: "Wren Tanaka", title: "Neon Commuter", year: 2020, genre: "City Pop",
            songs: "Neon Commuter|Platform Nine|Rain on the Overpass|Vending Machine Love|Midnight Express|Umbrella Girl|City Lights Again|Sunset Line|Last Train Home|Aoi|Skyline Drive",
            art: S(style: 1, pal: ["#2a1b5e", "#ff7eb6", "#ffe27a", "#3fb8c7", "#1b1250"], text: true), guests: [6: "Aki Mori"]),
        Def(artist: "Wren Tanaka", title: "Rainy Season Tapes", year: 2023, genre: "City Pop", ext: "mp3",
            songs: "Tsuyu|Rainy Season|Cassette Girl|Window Fog|Convenience Store|Blue Hydrangea|Wet Asphalt|Slow Elevator|Paper Umbrella|Evening Tape",
            art: S(style: 9, pal: ["#1b2b4a", "#4ea8de", "#f7b5ca", "#8e6bd1", "#ffffff"])),
    ]

    private static let incoming: [Def] = [
        Def(artist: "Tomasz Brandt", title: "Glass Weather", year: 2020, genre: "Ambient", songs: "", art: nil), // already on the Y2
        Def(artist: "Wren Tanaka", title: "Midnight Platform", year: 2025, genre: "City Pop, 2025, LP",
            songs: "Midnight Platform|Departure Board|Soft Rain Radio|Night Bus Lover|Glass Elevator|Hanabi|Rooftop Antenna|Blue Hour Express|Final Stop",
            art: S(style: 4, pal: ["#2b1055", "#ff6fa5", "#ffd9b0", "#7a5cff", "#ffffff"], text: true, v: 1)),
        Def(artist: "Cassia Doyle", title: "Salt & Honey", year: 2024, genre: "Indie Folk",
            songs: "Salt & Honey|Wool Coat|Lantern Hill|Slow Dance in the Kitchen|Thistle|Ferry Home|Greenhouse|Small Hours|Hush",
            art: S(style: 8, pal: ["#efe3cf", "#d9822b", "#4a7c59", "#e9c46a", "#2b2d42"], text: true, v: 1)),
        Def(artist: "Paper Lanterns", title: "Afterparty Tapes", year: 2025, genre: "Indie Rock",
            songs: "Afterparty|Coat Check|Cab Fare|Bad Karaoke|Borrowed Jacket|Side Door|Sunrise Delivery|Groggy|Keys Under the Mat|Day Two",
            art: S(style: 0, pal: ["#e9efe6", "#2a6f6b", "#e5593b", "#f0c14b", "#17212b"], text: true, v: 1)),
        Def(artist: "Dax Moreno", title: "Calle Nueva", year: 2025, genre: "Latin",
            songs: "Calle Nueva|Dos Mil Veinticinco|Sol Sobre el Puerto|Azul Profundo|Fiesta Chica|Camina Conmigo|Terraza|Medianoche|Gracias",
            art: S(style: 3, pal: ["#e9e2d0", "#c1272d", "#1f3f66", "#e9e2d0", "#141414"], text: true, v: 1)),
    ]

    static func start(_ m: AppModel) {
        m.device.model = "Y2"
        m.device.totalBytes = 63_000_000_000; m.device.freeBytes = 41_300_000_000
        m.device.state = .ready

        // Every picture at once, once per album.
        let specs = onY2 + incoming
        var jobs: [(DemoArt.Spec, String, String)] = [], slot: [Int: Int] = [:]
        for (i, d) in specs.enumerated() {
            if let a = d.art { slot[i] = jobs.count; jobs.append((a, d.title, d.artist)) }
        }
        let pics = DemoArt.renderAll(jobs)
        func picture(_ i: Int) -> NSImage? { slot[i].flatMap { pics[$0] } }

        var next: UInt32 = 1000
        var library: [Album] = []
        for (i, d) in onY2.enumerated() {
            let a = album(d, onY2: true, id: &next)
            a.thumbnail = picture(i)
            library.append(a)
            if d.title == "Blue Hour Sessions" { // the same album again, as MP3
                var mp3 = d; mp3.ext = "mp3"
                let b = album(mp3, onY2: true, id: &next, folderSuffix: " (MP3)")
                b.thumbnail = picture(i)
                a.copies = [b.id]; b.copies = [a.id]
                library.append(b)
            }
        }
        library.sort { ($0.artist.lowercased(), $0.title.lowercased()) < ($1.artist.lowercased(), $1.title.lowercased()) }
        // Suggestions, as the rules would make them.
        for a in library {
            if a.title == "Dust Road Hymns" {
                for t in a.tracks {
                    if let g = t.tags.values[.artist]?.first, g.contains(" & ") {
                        t.fixes.append(Fix(field: .artist, old: g, new: g.replacingOccurrences(of: " & ", with: ";"), reason: "Split co-artists so each gets their own entry"))
                    }
                    t.fixes.append(Fix(field: .genre, old: "Country, 2016, LP", new: "Country", reason: "Drop years and format words; split on commas"))
                }
            }
            if a.title == "Slow Weather" {
                for t in a.tracks.prefix(3) {
                    t.tags.values[.artist] = ["Mara Lindqvist feat. Oswin Hale"]
                    t.fixes.append(Fix(field: .artist, old: "Mara Lindqvist feat. Oswin Hale", new: "Mara Lindqvist;Oswin Hale", reason: "Split co-artists so each gets their own entry"))
                }
            }
        }
        for a in library {
            if a.title == "Long Division" { for t in a.tracks { t.tags.values[.date] = nil } }
            if a.title == "Salt Flats" { for t in a.tracks { t.tags.values[.genre] = nil } }
            if a.title == "Wax Hands" { for t in a.tracks.prefix(4) { t.tags.values[.date] = nil } }
        }
        m.library = library

        let root = URL(fileURLWithPath: "/Users/demo/New Music")
        var list: [Album] = []
        for (j, d) in incoming.enumerated() {
            var d = d
            if j == 0 { // same album as the one on the Y2
                let src = onY2.first { $0.title == d.title }!
                d.songs = src.songs; d.art = src.art
            }
            let a = album(d, onY2: false, id: &next, root: root)
            a.thumbnail = j == 0 ? library.first { $0.title == d.title }?.thumbnail : picture(onY2.count + j)
            if j == 0 {
                a.deviceMatch = .same(library.first { $0.title == d.title }?.remoteFolder ?? "", missing: 0); a.include = false
            }
            if d.title == "Midnight Platform" {
                for t in a.tracks.prefix(3) {
                    t.fixes.append(Fix(field: .artist, old: t.tags.first(.artist), new: "Wren Tanaka;Aki Mori", reason: "Split co-artists so each gets their own entry"))
                }
                a.tracks[0].fixes.append(Fix(field: .genre, old: "City Pop, 2025, LP", new: "City Pop", reason: "Drop years and format words; split on commas"))
            }
            list.append(a)
        }
        m.incoming = list
        m.incomingRoot = root
    }

    /// A pretend online lookup.
    @MainActor static func lookUp(_ a: Album) async throws {
        try await Task.sleep(for: .seconds(0.6))
        let d = onY2.first { $0.title == a.title }
        let m = Lookup.Match(release: .init(id: "", title: a.title), score: 0.97)
        a.offer(m, group: .init(id: "", date: d.map { "\($0.year)" }, genres: d.map { [.init(name: $0.genre, count: 1)] }), songs: nil)
        guard !a.hasArt else { return }
        let jobs: [(DemoArt.Spec, String, String)] = [
            (S(style: 5, pal: ["#1f2a30", "#d8c9a7", "#e0803a", "#000000", "#efe9da"], text: true), a.title, a.artist),
            (S(style: 6, pal: ["#1f2a30", "#d8c9a7", "#e0803a", "#5b7a78", "#efe9da"]), a.title, a.artist),
            (S(style: 8, pal: ["#efe9da", "#1f2a30", "#e0803a", "#5b7a78", "#1f2a30"], text: true), a.title, a.artist)]
        a.foundCovers = DemoArt.renderAll(jobs).compactMap { img in
            guard let img, let t = img.tiffRepresentation else { return nil }
            return Lookup.Cover(data: t, image: img.scaled(to: 240))
        }
        a.coverPick = 0; a.coverTicked = true
    }

    private static func album(_ d: Def, onY2: Bool, id: inout UInt32, folderSuffix: String = "", root: URL? = nil) -> Album {
        let name = sanitize("\(d.artist) - \(d.title)") + folderSuffix
        let folder = (root ?? URL(fileURLWithPath: "/Demo")).appendingPathComponent(name)
        let titles = d.songs.split(separator: "|").map(String.init)
        let tracks = titles.enumerated().map { (i, title) -> Track in
            let n = i + 1
            var t = TagSet()
            var artists = [d.artist]
            if let g = d.guests[n] {
                artists = d.title == "Dust Road Hymns" ? ["\(d.artist) & \(g)"] : [d.artist, g]
            }
            if d.title == "Midnight Platform", i < 3 { artists = ["Wren Tanaka feat. Aki Mori"] }
            t.values = [.title: [title], .artist: artists, .albumArtist: [d.artist], .album: [d.title],
                        .genre: [d.genre], .track: ["\(n)"], .date: ["\(d.year)"]]
            t.hasEmbeddedArt = d.art != nil
            let h = DemoArt.hash("\(d.artist)|\(d.title)|\(title)")
            t.seconds = 128 + Int(h % 250) + (d.year < 1980 ? 40 : 0)
            let perSecond = d.ext == "flac" ? 95_000 + Int(h >> 20) % 40_000 : 31_000 + Int(h >> 20) % 9_000
            let size = Int64(t.seconds * perSecond)
            let file = String(format: "%02d %@.%@", n, sanitize(title), d.ext)
            let tr = Track(url: folder.appendingPathComponent(file), size: size, tags: t)
            if onY2 {
                id += 1
                tr.remote = Remote(id: id, path: "Music/\(name)/\(file)", size: UInt64(size))
            }
            return tr
        }
        return Album(folder: folder, tracks: tracks)
    }
}
