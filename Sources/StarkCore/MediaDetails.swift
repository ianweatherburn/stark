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

    /// The title's ids on public databases, for links to IMDb, TMDb and TVDB. For an episode,
    /// the show's.
    public struct ExternalIDs: Codable, Sendable, Hashable {
        public var imdb: String?
        public var tmdb: String?
        public var tvdb: String?
        /// Whether the ids are a show's (TMDb and TVDB use different addresses for shows).
        public var show: Bool

        public init(imdb: String? = nil, tmdb: String? = nil, tvdb: String? = nil, show: Bool) {
            self.imdb = imdb.flatMap(Self.clean)
            self.tmdb = tmdb.flatMap(Self.digits)
            self.tvdb = tvdb.flatMap(Self.digits)
            self.show = show
        }

        public var isEmpty: Bool { imdb == nil && tmdb == nil && tvdb == nil }

        /// IMDb ids look like tt0111161.
        static func clean(_ value: String) -> String? {
            let trimmed = value.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("tt"), trimmed.count <= 14, trimmed.dropFirst(2).allSatisfy(\.isNumber), trimmed.count > 2 else { return nil }
            return trimmed
        }

        static func digits(_ value: String) -> String? {
            let trimmed = value.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty, trimmed.count <= 12, trimmed.allSatisfy(\.isNumber) else { return nil }
            return trimmed
        }

        /// Reads Plex guids: `imdb://tt…`, `tmdb://…`, `tvdb://…`, and the older agents'
        /// `com.plexapp.agents.imdb://tt…?lang=en`, `…themoviedb://…`, `…thetvdb://123/1/2`.
        public static func plex(guids: [String], show: Bool) -> ExternalIDs {
            var imdb: String?, tmdb: String?, tvdb: String?
            for guid in guids {
                guard let range = guid.range(of: "://") else { continue }
                let scheme = guid[..<range.lowerBound].lowercased()
                var value = String(guid[range.upperBound...])
                if let cut = value.firstIndex(where: { $0 == "?" || $0 == "/" }) { value = String(value[..<cut]) }
                if scheme.hasSuffix("imdb") { imdb = imdb ?? value }
                else if scheme.hasSuffix("tmdb") || scheme.hasSuffix("themoviedb") { tmdb = tmdb ?? value }
                else if scheme.hasSuffix("tvdb") || scheme.hasSuffix("thetvdb") { tvdb = tvdb ?? value }
            }
            return ExternalIDs(imdb: imdb, tmdb: tmdb, tvdb: tvdb, show: show)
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
    public var externalIDs: ExternalIDs?
    /// The title in Plex Web or Silo's web app, when Stark knows the address.
    public var openURL: String?
    /// Your own rating of the title, 1 to 10 (five stars with halves), nil when unrated: the rating
    /// of the Plex account or Silo profile Stark signs in with.
    public var userRating: Int?
    /// For an episode, its season and show, which can be rated too.
    public var parents: [RatingParent]?

    public init(
        id: String, title: String, subtitle: String? = nil, mediaType: String? = nil, summary: String? = nil, tagline: String? = nil,
        posterPath: String? = nil, durationSeconds: Double? = nil, released: String? = nil, added: Date? = nil, year: Int? = nil,
        contentRating: String? = nil, genres: [String] = [], studios: [String] = [], directors: [String] = [], writers: [String] = [],
        cast: [CastMember] = [], files: [File] = [], externalIDs: ExternalIDs? = nil, openURL: String? = nil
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
        self.externalIDs = externalIDs
        self.openURL = openURL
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

/// A season or show above an episode, which can be rated on its own.
public struct RatingParent: Codable, Sendable, Hashable {
    public var id: String
    /// "season" or "show".
    public var kind: String
    /// "Season 2", or the show's name.
    public var title: String
    /// The show's name, for a season.
    public var showTitle: String?
    public var season: Int?
    /// Your rating, when the server reported it with the title; otherwise Stark's copy is used.
    public var userRating: Int?

    public init(id: String, kind: String, title: String, showTitle: String? = nil, season: Int? = nil, userRating: Int? = nil) {
        self.id = id
        self.kind = kind
        self.title = title
        self.showTitle = showTitle
        self.season = season
        self.userRating = userRating
    }
}
