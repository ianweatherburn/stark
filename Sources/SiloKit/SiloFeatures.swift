import Foundation
import StarkCore

/// `GET /api/v2/libraries`.
struct SiloLibraryList: Decodable {
    struct Library: Decodable {
        var id: String
        var name: String?
        var type: String?
        var enabled: Bool?
        var sort_order: Int?
    }
    var items: [Library]
}

/// `GET /api/v2/admin/catalog/items`: the movies, series and episodes in enabled libraries, with their files.
struct SiloAdminItems: Decodable {
    struct Item: Decodable {
        struct Version: Decodable {
            var file_size: Int64?
            var library_id: String?
            var resolution: String?
        }
        var content_id: String?
        var type: String?
        var added_at: String?
        var poster_url: String?
        var versions: [Version]?
    }
    var items: [Item]
    var page: SiloHistoryPage.Page?
}

/// `GET /api/v2/catalog`: one page of cards.
struct SiloCatalogCards: Decodable {
    struct Card: Decodable {
        var content_id: String?
        var type: String?
        var title: String?
        var series_title: String?
        var series_id: String?
        var season_number: Int?
        var episode_number: Int?
        var year: Int?
        var added_at: String?
        var poster_url: String?
        var series_poster_url: String?
        var backdrop_url: String?
        var series_backdrop_url: String?
    }
    var items: [Card]
}

extension SiloClient {
    /// A title's poster path (an episode's is its series poster), from the admin catalog, which an
    /// admin key reads without naming a household profile. Silo signs these links and they expire,
    /// so callers keep them only briefly.
    public func posterImage(contentID: String) async throws -> String? {
        let page = try await get("api/v2/admin/catalog/items", query: [("content_ids", contentID), ("limit", "1")], as: SiloAdminItems.self)
        return Self.posterImage(page)
    }

    static func posterImage(_ page: SiloAdminItems) -> String? {
        page.items.first?.poster_url.flatMap { isImagePath($0) ? $0 : nil }
    }

    /// The server's movie and TV libraries, in Silo's own order. Books, podcasts and manga are left out.
    public func libraries() async throws -> [LibraryInfo] {
        Self.libraries(try await get("api/v2/libraries", as: SiloLibraryList.self).items)
    }

    static func libraries(_ items: [SiloLibraryList.Library]) -> [LibraryInfo] {
        items
            .filter { $0.enabled != false }
            .sorted { ($0.sort_order ?? .max) < ($1.sort_order ?? .max) }
            .compactMap { library in
                let kind: String
                switch library.type {
                case "movies": kind = "movie"
                case "series": kind = "show"
                case "mixed": kind = "mixed"
                default: return nil
                }
                return LibraryInfo(id: library.id, name: library.name ?? "Library", kind: kind)
            }
    }

    /// Counts a library's movies, series and episodes, adds up its file sizes and finds its
    /// oldest item, 200 items a request.
    public func libraryFacts(_ library: LibraryInfo) async throws -> LibraryFacts {
        guard Self.isSafeID(library.id) else { throw ServerClientError.notFound }
        var facts = LibraryFacts()
        var movies = 0, shows = 0, episodes = 0
        var size: Int64 = 0
        var resolutions: [String: Int] = [:]
        var newest: (id: String, at: Date)?
        var cursor: String?
        var pages = 0
        repeat {
            var query = [("library_id", library.id), ("limit", "200")]
            if let cursor { query.append(("cursor", cursor)) }
            let page = try await get("api/v2/admin/catalog/items", query: query, as: SiloAdminItems.self)
            for item in page.items {
                switch item.type {
                case "movie": movies += 1
                case "series": shows += 1
                case "episode": episodes += 1
                default: continue
                }
                let versions = (item.versions ?? []).filter { $0.library_id == nil || $0.library_id == library.id }
                size += versions.reduce(0) { $0 + ($1.file_size ?? 0) }
                if item.type != "series", let label = Resolution.label(versions.first?.resolution) { resolutions[label, default: 0] += 1 }
                guard let added = item.added_at.flatMap(Self.parseDate) else { continue }
                if facts.oldestAddedAt.map({ added < $0 }) ?? true { facts.oldestAddedAt = added }
                if item.type != "episode", let id = item.content_id, newest.map({ added > $0.at }) ?? true { newest = (id, added) }
            }
            cursor = page.page?.has_more == true ? page.page?.next_cursor : nil
            pages += 1
        } while cursor != nil && pages < 5000
        if library.kind != "show" { facts.movies = movies }
        if library.kind != "movie" {
            facts.shows = shows
            facts.episodes = episodes
        }
        facts.sizeBytes = size
        facts.resolutions = resolutions
        facts.backdropItem = newest?.id
        return facts
    }

    /// The newest movies and episodes, from Silo's catalog sorted by date added. Unlike Silo's
    /// own Recently Added, this keeps titles someone has already watched.
    public func recentlyAdded(movies: Bool, episodes: Bool, limit: Int, posterPath: (String) -> String?) async throws -> [AddedItem] {
        var cards: [SiloCatalogCards.Card] = []
        for (wanted, type) in [(movies, "movie"), (episodes, "episode")] where wanted {
            cards += try await get(
                "api/v2/catalog", query: [("type", type), ("sort", "-added_at"), ("limit", String(limit)), ("skip_total", "true")], as: SiloCatalogCards.self
            ).items
        }
        return Self.added(cards, limit: limit, posterPath: posterPath)
    }

    static func added(_ cards: [SiloCatalogCards.Card], limit: Int, posterPath: (String) -> String?) -> [AddedItem] {
        cards
            .map { ($0, $0.added_at.flatMap(parseDate)) }
            .sorted { ($0.1 ?? .distantPast) > ($1.1 ?? .distantPast) }
            .prefix(limit)
            .compactMap { card, added in
                guard let id = card.content_id, card.type == "movie" || card.type == "episode" else { return nil }
                let episode = card.type == "episode"
                return AddedItem(
                    id: id, kind: card.type ?? "movie", title: card.title ?? "Untitled",
                    show: episode ? card.series_title : nil, season: episode ? card.season_number : nil, episode: episode ? card.episode_number : nil,
                    year: card.year,
                    posterPath: ((episode ? card.series_poster_url : nil) ?? card.poster_url).flatMap { proxied($0, posterPath) },
                    backdropPath: ((episode ? card.series_backdrop_url : nil) ?? card.backdrop_url).flatMap { proxied($0, posterPath) },
                    addedAt: added
                )
            }
    }
}

/// A movie or episode Silo added, for Stark's new-media alerts.
public struct SiloAddedItem: Sendable, Equatable {
    public var id: String
    /// "movie" or "episode".
    public var kind: String
    public var title: String
    public var year: Int?
    public var seriesID: String?
    public var series: String?
    public var season: Int?
    public var episode: Int?
    public var addedAt: Date
    /// The poster path on the server (the series poster for an episode).
    public var poster: String?
    public var library: String

    public init(id: String, kind: String, title: String, year: Int? = nil, seriesID: String? = nil, series: String? = nil, season: Int? = nil,
                episode: Int? = nil, addedAt: Date, poster: String? = nil, library: String) {
        self.id = id
        self.kind = kind
        self.title = title
        self.year = year
        self.seriesID = seriesID
        self.series = series
        self.season = season
        self.episode = episode
        self.addedAt = addedAt
        self.poster = poster
        self.library = library
    }
}

extension SiloClient {
    /// How many of each library's newest items one check reads.
    static let newItemsPageSize = 50

    /// The newest movies and episodes in one library, newest first: one small request per
    /// library and type.
    public func newestItems(in library: LibraryInfo) async throws -> [SiloAddedItem] {
        guard Self.isSafeID(library.id) else { throw ServerClientError.notFound }
        let types: [String] = switch library.kind {
        case "movie": ["movie"]
        case "show": ["episode"]
        default: ["movie", "episode"]
        }
        var cards: [SiloCatalogCards.Card] = []
        for type in types {
            cards += try await get(
                "api/v2/catalog",
                query: [("library_id", library.id), ("type", type), ("sort", "-added_at"), ("limit", String(Self.newItemsPageSize)), ("skip_total", "true")],
                as: SiloCatalogCards.self
            ).items
        }
        return Self.newestItems(cards, library: library.name)
    }

    static func newestItems(_ cards: [SiloCatalogCards.Card], library: String) -> [SiloAddedItem] {
        cards.compactMap { card in
            guard let id = card.content_id, let type = card.type, type == "movie" || type == "episode",
                  let added = card.added_at.flatMap(parseDate) else { return nil }
            let episode = type == "episode"
            let poster = (episode ? card.series_poster_url : nil) ?? card.poster_url
            return SiloAddedItem(
                id: id, kind: type, title: card.title ?? "Untitled", year: card.year,
                seriesID: episode ? card.series_id : nil, series: episode ? card.series_title : nil,
                season: episode ? card.season_number : nil, episode: episode ? card.episode_number : nil,
                addedAt: added, poster: poster.flatMap { isImagePath($0) ? $0 : nil }, library: library
            )
        }
    }
}
