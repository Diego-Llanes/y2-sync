import Foundation
import CTagLib

/// The tag fields Y2Sync looks at and may change.
enum Field: String, CaseIterable, Codable {
    case title = "TITLE", artist = "ARTIST", albumArtist = "ALBUMARTIST", album = "ALBUM"
    case genre = "GENRE", track = "TRACKNUMBER", disc = "DISCNUMBER", date = "DATE"

    var label: String {
        switch self {
        case .title: "Title"
        case .artist: "Artist"
        case .albumArtist: "Album Artist"
        case .album: "Album"
        case .genre: "Genre"
        case .track: "Track #"
        case .disc: "Disc #"
        case .date: "Year"
        }
    }
}

struct TagSet: Equatable {
    /// Every value TagLib reports, per field (ID3v2.4 and Vorbis allow many).
    var values: [Field: [String]] = [:]
    var hasEmbeddedArt = false
    var seconds = 0

    func first(_ f: Field) -> String { values[f]?.first ?? "" }
    func joined(_ f: Field) -> String { (values[f] ?? []).joined(separator: ";") }
    var trackNumber: Int { Int(first(.track).split(separator: "/").first ?? "") ?? 0 }
    var discNumber: Int { Int(first(.disc).split(separator: "/").first ?? "") ?? 0 }
}

enum TagIO {
    static let setup: Void = {
        taglib_set_strings_unicode(1)
        taglib_set_string_management_enabled(0)
    }()

    static func read(_ url: URL) -> TagSet? {
        _ = setup
        guard let f = taglib_file_new(url.path) else { return nil }
        defer { taglib_file_free(f) }
        guard taglib_file_is_valid(f) != 0 else { return nil }
        var t = TagSet()
        for field in Field.allCases {
            guard let list = taglib_property_get(f, field.rawValue) else { continue }
            var out: [String] = []
            var i = 0
            while let p = list[i] { out.append(String(cString: p)); i += 1 }
            taglib_property_free(list)
            if !out.isEmpty { t.values[field] = out }
        }
        if let keys = taglib_complex_property_keys(f) {
            var i = 0
            while let k = keys[i] { if String(cString: k) == "PICTURE" { t.hasEmbeddedArt = true }; i += 1 }
            taglib_complex_property_free_keys(keys)
        }
        if let ap = taglib_file_audioproperties(f) { t.seconds = Int(taglib_audioproperties_length(ap)) }
        return t
    }

    static func embeddedArt(_ url: URL) -> Data? {
        _ = setup
        guard let f = taglib_file_new(url.path) else { return nil }
        defer { taglib_file_free(f) }
        guard taglib_file_is_valid(f) != 0, let props = taglib_complex_property_get(f, "PICTURE") else { return nil }
        defer { taglib_complex_property_free(props) }
        var pic = TagLib_Complex_Property_Picture_Data()
        taglib_picture_from_complex_property(props, &pic)
        guard let d = pic.data, pic.size > 0 else { return nil }
        return Data(bytes: d, count: Int(pic.size))
    }

    /// Writes single values to a file (meant for a staged copy, never the source).
    static func write(_ url: URL, _ changes: [Field: String]) throws {
        _ = setup
        guard let f = taglib_file_new(url.path), taglib_file_is_valid(f) != 0 else {
            throw SyncError("TagLib could not open \(url.lastPathComponent)")
        }
        defer { taglib_file_free(f) }
        for (field, value) in changes {
            taglib_property_set(f, field.rawValue, value.isEmpty ? nil : value)
        }
        guard taglib_file_save(f) != 0 else { throw SyncError("TagLib could not save \(url.lastPathComponent)") }
    }
}

struct SyncError: LocalizedError {
    let message: String
    init(_ m: String) { message = m }
    var errorDescription: String? { message }
}
