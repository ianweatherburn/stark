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

    public init(id: String, kind: String, title: String, show: String? = nil, season: Int? = nil, episode: Int? = nil, year: Int? = nil,
                posterPath: String? = nil, backdropPath: String? = nil, addedAt: Date? = nil) {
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
    }
}

/// One play of a movie or episode from a server's own history.
public struct HistoryPlay: Sendable, Equatable {
    public var at: Date
    public var isMovie: Bool
    /// The movie or episode.
    public var itemID: String
    /// The movie, or the show an episode belongs to.
    public var groupKey: String
    /// The movie's or the show's title.
    public var title: String
    public var userID: String
    public var userName: String?
    /// Time watched. Plex's history has none, so Stark fills in the item's length.
    public var seconds: Double?
    /// A Plex image path for the poster.
    public var posterImage: String?

    public init(at: Date, isMovie: Bool, itemID: String, groupKey: String, title: String, userID: String, userName: String? = nil,
                seconds: Double? = nil, posterImage: String? = nil) {
        self.at = at
        self.isMovie = isMovie
        self.itemID = itemID
        self.groupKey = groupKey
        self.title = title
        self.userID = userID
        self.userName = userName
        self.seconds = seconds
        self.posterImage = posterImage
    }
}
