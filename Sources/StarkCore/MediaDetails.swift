import Foundation

/// What the library knows about one movie, show or episode, in the same shape for Plex and Silo.
/// Shown when Info is pressed on a stream.
public struct MediaDetails: Codable, Sendable, Hashable {
    public struct File: Codable, Sendable, Hashable {
        public var name: String?
        /// The folder the file is in.
        public var folder: String?
        public var sizeBytes: Int64?
        public var bitrateKbps: Int?
        public var container: String?
        /// "1920x960, 1.85"
        public var resolution: String?
        /// "1080p, H264, 10200 kbps, 23.976 fps, 8 bit, 4:2:0"
        public var video: String?
        /// One line per audio track: "English, EAC3 5.1, 768 kbps".
        public var audio: [String]
        /// One line per subtitle track: "French Forced, SRT".
        public var subtitles: [String]

        public init(
            name: String? = nil, folder: String? = nil, sizeBytes: Int64? = nil, bitrateKbps: Int? = nil, container: String? = nil,
            resolution: String? = nil, video: String? = nil, audio: [String] = [], subtitles: [String] = []
        ) {
            self.name = name
            self.folder = folder
            self.sizeBytes = sizeBytes
            self.bitrateKbps = bitrateKbps
            self.container = container
            self.resolution = resolution
            self.video = video
            self.audio = audio
            self.subtitles = subtitles
        }
    }

    public struct CastMember: Codable, Sendable, Hashable, Identifiable {
        /// The server's id for the person, used to list their titles.
        public var id: String
        public var name: String
        public var character: String?
        /// Stark's own address for the photo.
        public var photoPath: String?

        public init(id: String, name: String, character: String? = nil, photoPath: String? = nil) {
            self.id = id
            self.name = name
            self.character = character
            self.photoPath = photoPath
        }
    }

    /// The server's id for the item.
    public var id: String
    public var title: String
    /// "S1 · E9 – The Getaway" for an episode, with `title` holding the show.
    public var subtitle: String?
    public var mediaType: String?
    public var summary: String?
    public var tagline: String?
    public var posterPath: String?
    public var durationSeconds: Double?
    /// "2023-06-22"
    public var released: String?
    public var added: Date?
    public var year: Int?
    public var contentRating: String?
    public var genres: [String]
    public var studios: [String]
    public var directors: [String]
    public var writers: [String]
    public var cast: [CastMember]
    public var files: [File]

    public init(
        id: String, title: String, subtitle: String? = nil, mediaType: String? = nil, summary: String? = nil, tagline: String? = nil,
        posterPath: String? = nil, durationSeconds: Double? = nil, released: String? = nil, added: Date? = nil, year: Int? = nil,
        contentRating: String? = nil, genres: [String] = [], studios: [String] = [], directors: [String] = [], writers: [String] = [],
        cast: [CastMember] = [], files: [File] = []
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.mediaType = mediaType
        self.summary = summary
        self.tagline = tagline
        self.posterPath = posterPath
        self.durationSeconds = durationSeconds
        self.released = released
        self.added = added
        self.year = year
        self.contentRating = contentRating
        self.genres = genres
        self.studios = studios
        self.directors = directors
        self.writers = writers
        self.cast = cast
        self.files = files
    }
}

/// The movies and shows on one server that a person appears in.
public struct PersonCredits: Codable, Sendable, Hashable {
    public struct Item: Codable, Sendable, Hashable, Identifiable {
        public var id: String
        public var title: String
        /// The show and episode, for an episode.
        public var subtitle: String?
        public var mediaType: String?
        public var year: Int?
        public var posterPath: String?

        public init(id: String, title: String, subtitle: String? = nil, mediaType: String? = nil, year: Int? = nil, posterPath: String? = nil) {
            self.id = id
            self.title = title
            self.subtitle = subtitle
            self.mediaType = mediaType
            self.year = year
            self.posterPath = posterPath
        }
    }

    public var id: String
    public var name: String
    public var photoPath: String?
    public var items: [Item]

    public init(id: String, name: String, photoPath: String? = nil, items: [Item] = []) {
        self.id = id
        self.name = name
        self.photoPath = photoPath
        self.items = items
    }
}

public enum MediaFormat {
    /// "3.6 GB"
    public static func size(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter.string(fromByteCount: bytes)
    }

    /// "48/24" for 48 kHz at 24 bits, or "48 kHz" when the bit depth is unknown.
    public static func sample(rate: Int?, bitDepth: Int?) -> String? {
        guard let rate, rate > 0 else { return nil }
        let khz = rate % 1000 == 0 ? "\(rate / 1000)" : String(format: "%.1f", Double(rate) / 1000)
        if let bitDepth, bitDepth > 0 { return "\(khz)/\(bitDepth)" }
        return "\(khz) kHz"
    }

    public static func channels(_ channels: Int) -> String {
        switch channels {
        case 1: "Mono"
        case 2: "Stereo"
        case 6: "5.1"
        case 8: "7.1"
        default: "\(channels) ch"
        }
    }

    /// Joins the parts that are present with ", ".
    public static func list(_ parts: String?...) -> String? {
        let present = parts.compactMap { $0?.isEmpty == false ? $0 : nil }
        return present.isEmpty ? nil : present.joined(separator: ", ")
    }

    /// The last path component and the folder holding it, for both / and \ paths.
    public static func split(path: String) -> (name: String, folder: String?) {
        guard let index = path.lastIndex(where: { $0 == "/" || $0 == "\\" }) else { return (path, nil) }
        let folder = String(path[..<index])
        return (String(path[path.index(after: index)...]), folder.isEmpty ? nil : folder)
    }
}
