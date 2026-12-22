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


/// How a Now Playing Media row is sorted.
public enum ShelfSort: String, Codable, Sendable, CaseIterable {
    /// Shows only: when the show last gained an episode.
    case lastEpisode
    case added
    case released
    case rating
}

/// How Insights > Library lists a library: by title, or as a Media row sorts.
public enum BrowseSort: String, Sendable, CaseIterable {
    case title, lastEpisode, added, released, rating

    public var shelfSort: ShelfSort? { ShelfSort(rawValue: rawValue) }
}

/// One poster on a Now Playing Media row: a movie or a show, with the value it was sorted on.
public struct ShelfItem: Codable, Sendable, Equatable {
    /// The movie's or show's id on its server.
    public var id: String
    /// "movie" or "show".
    public var kind: String
    public var title: String
    public var year: Int?
    public var posterPath: String?
    /// When the movie or show was added.
    public var addedAt: Date?
    /// Shows: when the newest episode was added, where Stark knows it.
    public var lastEpisodeAt: Date?
    /// Shows: the season and episode added last, where Stark knows them.
    public var lastSeason: Int?
    public var lastEpisode: Int?
    /// Release (or first air) date, YYYY-MM-DD.
    public var releaseDate: String?
    /// 0 to 10: Plex's audience rating, Silo's TMDB (or IMDb) rating.
    public var rating: Double?
    /// The libraries holding a copy, where the server has the title in more than one.
    public var libraries: [String]?

    public init(id: String, kind: String, title: String, year: Int? = nil, posterPath: String? = nil, addedAt: Date? = nil,
                lastEpisodeAt: Date? = nil, lastSeason: Int? = nil, lastEpisode: Int? = nil, releaseDate: String? = nil,
                rating: Double? = nil, libraries: [String]? = nil) {
        self.id = id
        self.kind = kind
        self.title = title
        self.year = year
        self.posterPath = posterPath
        self.addedAt = addedAt
        self.lastEpisodeAt = lastEpisodeAt
        self.lastSeason = lastSeason
        self.lastEpisode = lastEpisode
        self.releaseDate = releaseDate
        self.rating = rating
        self.libraries = libraries
    }

    /// The value the row is sorted on, as a comparable number (nil sorts last either way).
    public func sortValue(_ sort: ShelfSort) -> Double? {
        switch sort {
        case .lastEpisode: return lastEpisodeAt?.timeIntervalSince1970
        case .added: return addedAt?.timeIntervalSince1970
        case .released:
            guard let releaseDate else { return year.map { Double($0) * 10_000 } }
            let digits = releaseDate.prefix(10).filter(\.isNumber)
            return digits.count == 8 ? Double(digits) : year.map { Double($0) * 10_000 }
        case .rating: return rating
        }
    }

    /// Orders items by a sort, newest or highest first when `descending`; items without the value go last.
    public static func ordered(_ items: [ShelfItem], by sort: ShelfSort, descending: Bool) -> [ShelfItem] {
        items.enumerated().sorted { left, right in
            let a = left.element.sortValue(sort), b = right.element.sortValue(sort)
            switch (a, b) {
            case let (a?, b?) where a != b: return descending ? a > b : a < b
            case (nil, _?): return false
            case (_?, nil): return true
            default: return left.offset < right.offset
            }
        }.map(\.element)
    }
}
