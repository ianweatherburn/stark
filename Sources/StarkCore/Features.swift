import Foundation

/// A movie or TV library on a server.
public struct LibraryInfo: Codable, Sendable, Equatable {
    /// "movie", "show", or "mixed" (a Silo library with both).
    public var id: String
    public var name: String
    public var kind: String
    /// When the library was created, where the server says (Plex).
    public var createdAt: Date?

    public init(id: String, name: String, kind: String, createdAt: Date? = nil) {
        self.id = id
        self.name = name
        self.kind = kind
        self.createdAt = createdAt
    }
}

/// What Stark counted in a library: titles, size on disk, oldest item, and a backdrop.
public struct LibraryFacts: Codable, Sendable, Equatable {
    public var movies: Int?
    public var shows: Int?
    public var episodes: Int?
    public var sizeBytes: Int64?
    public var oldestAddedAt: Date?
    /// A Plex image path for the backdrop.
    public var backdropImage: String?
    /// A Silo item whose artwork is the backdrop; Silo's image links expire, so Stark keeps the item.
    public var backdropItem: String?
    /// Movies (or episodes) by resolution label, from each one's first file.
    public var resolutions: [String: Int]?

    public init() {}
}

/// One newly added movie or episode.
public struct AddedItem: Codable, Sendable, Equatable {
    public var id: String
    /// "movie" or "episode".
    public var kind: String
    public var title: String
    public var show: String?
    public var season: Int?
    public var episode: Int?
    public var year: Int?
    public var posterPath: String?
    public var backdropPath: String?
    public var addedAt: Date?
    /// The libraries holding a copy (for example "Movies" and "Movies 4K"), where the server has
    /// the same title in more than one.
    public var libraries: [String]?

    public init(id: String, kind: String, title: String, show: String? = nil, season: Int? = nil, episode: Int? = nil, year: Int? = nil,
                posterPath: String? = nil, backdropPath: String? = nil, addedAt: Date? = nil, libraries: [String]? = nil) {
        self.id = id
        self.kind = kind
        self.title = title
        self.show = show
        self.season = season
        self.episode = episode
        self.year = year
        self.posterPath = posterPath
        self.backdropPath = backdropPath
        self.addedAt = addedAt
        self.libraries = libraries
    }
}

