import Foundation
import StarkCore

/// `GET /api/v2/catalog` for browsing: one page of cards with Silo's cursor.
struct SiloBrowseCards: Decodable {
    struct Card: Decodable {
        var content_id: String?
        var type: String?
        var title: String?
        var year: Int?
        var season_number: Int?
        var episode_number: Int?
        var episode_count: Int?
        var poster_url: String?
        var still_url: String?
        var series_title: String?
        var series_poster_url: String?
    }
    var items: [Card]
    var page: SiloHistoryPage.Page?
    var total: Int?
}

/// `GET /api/v2/catalog/filters`: the values each facet has in a library.
struct SiloCatalogFilters: Decodable {
    var genres: [String]?
    var content_ratings: [String]?
}

/// `GET /api/v2/collections/server`: visible server collections, grouped by library.
struct SiloServerCollections: Decodable {
    struct Library: Decodable {
        struct Collection: Decodable {
            var id: String?
            var title: String?
            var item_count: Int?
            var poster_url: String?
        }
        var library_id: String?
        var collections: [Collection]?
    }
    var libraries: [Library]?
}

extension SiloClient {
    static let browsePageSize = 100

    /// The filters Silo's catalog takes as plain parameters: genre, decade and content rating.
    public static let browseFilters = [
        BrowseFilter(key: "genre", title: "Genre", kind: "list"),
        BrowseFilter(key: "decade", title: "Decade", kind: "list"),
        BrowseFilter(key: "content_rating", title: "Content Rating", kind: "list"),
    ]

    /// One page of a library's movies or series, by title, optionally filtered.
    public func browse(library: String, kind: String, filter: String?, value: String?, cursor: String?, sort: BrowseSort = .title, descending: Bool = false,
                       posterPath: (String) -> String?) async throws -> BrowsePage {
        guard Self.isSafeID(library) else { throw ServerClientError.notFound }
        let order = sort.shelfSort.map { Self.shelfSortField($0, descending: descending) } ?? (descending ? "-title" : "title")
        var query = [("library_id", library), ("type", kind == "show" ? "series" : kind == "mixed" ? "video" : "movie"), ("sort", order),
                     ("limit", String(Self.browsePageSize))]
        if let cursor {
            guard cursor.count <= 2000 else { throw ServerClientError.notFound }
            query.append(("cursor", cursor))
        }
        if let filter, let value {
            guard value.count <= 200 else { throw ServerClientError.notFound }
            switch filter {
            case "genre": query.append(("genre", value))
            case "content_rating": query.append(("content_rating", value))
            case "decade":
                guard let start = Int(value), (1800...2200).contains(start) else { throw ServerClientError.notFound }
                query += [("year_min", String(start)), ("year_max", String(start + 9))]
            default: throw ServerClientError.notFound
            }
        }
        return Self.page(try await get("api/v2/catalog", query: query, as: SiloBrowseCards.self), posterPath: posterPath)
    }

    static func page(_ cards: SiloBrowseCards, posterPath: (String) -> String?) -> BrowsePage {
        BrowsePage(
            items: cards.items.compactMap { browseItem($0, posterPath: posterPath) }, total: cards.total,
            next: cards.page?.has_more == true ? cards.page?.next_cursor : nil
        )
    }

    static func browseItem(_ card: SiloBrowseCards.Card, posterPath: (String) -> String?) -> BrowseItem? {
        guard let id = card.content_id else { return nil }
        let kind: String
        switch card.type {
        case "movie": kind = "movie"
        case "series": kind = "show"
        case "season": kind = "season"
        case "episode": kind = "episode"
        case nil where card.season_number != nil && card.episode_number == nil: kind = "season"
        case nil where card.episode_number != nil: kind = "episode"
        default: return nil
        }
        let image = kind == "episode" ? (card.still_url ?? card.poster_url) : card.poster_url
        return BrowseItem(
            id: id, kind: kind, title: card.title ?? (kind == "season" ? card.season_number.map { "Season \($0)" } ?? "Season" : "Untitled"),
            year: card.year, count: kind == "season" ? card.episode_count : nil,
            index: kind == "season" ? card.season_number : kind == "episode" ? card.episode_number : nil,
            posterPath: image.flatMap { proxied($0, posterPath) }
        )
    }

    /// The values of one filter in a library.
    public func browseFilterValues(library: String, kind: String, filter: String) async throws -> [BrowseFilterValue] {
        guard Self.isSafeID(library) else { throw ServerClientError.notFound }
        if filter == "decade" {
            let thisDecade = Calendar(identifier: .gregorian).component(.year, from: Date()) / 10 * 10
            return stride(from: thisDecade, through: 1910, by: -10).map { BrowseFilterValue(value: String($0), title: "\($0)s") }
        }
        let facets = try await get(
            "api/v2/catalog/filters",
            query: [("library_id", library), ("type", kind == "show" ? "series" : kind == "mixed" ? "video" : "movie"), ("skip_technical", "true")],
            as: SiloCatalogFilters.self
        )
        let values: [String]
        switch filter {
        case "genre": values = facets.genres ?? []
        case "content_rating": values = facets.content_ratings ?? []
        default: throw ServerClientError.notFound
        }
        return values.map { BrowseFilterValue(value: $0, title: $0) }
    }

    /// A library's collections.
    public func browseCollections(library: String, posterPath: (String) -> String?) async throws -> BrowsePage {
        guard Self.isSafeID(library) else { throw ServerClientError.notFound }
        let groups = try await get("api/v2/collections/server", as: SiloServerCollections.self).libraries ?? []
        let collections = groups.filter { $0.library_id == library }.flatMap { $0.collections ?? [] }
        return BrowsePage(items: collections.compactMap { collection in
            guard let id = collection.id else { return nil }
            return BrowseItem(id: id, kind: "collection", title: collection.title ?? "Collection", count: collection.item_count,
                              posterPath: collection.poster_url.flatMap { $0.isEmpty ? nil : Self.proxied($0, posterPath) })
        }, total: collections.count)
    }

    /// The titles in a collection, the seasons of a series, or the episodes of a season.
    public func browseChildren(of id: String, kind: String, library: String, cursor: String?, posterPath: (String) -> String?) async throws -> BrowsePage {
        guard Self.isSafeID(id), Self.isSafeID(library) else { throw ServerClientError.notFound }
        switch kind {
        case "collection":
            var query = [("source", "library_collection"), ("collection_id", id), ("library_id", library), ("limit", String(Self.browsePageSize))]
            if let cursor {
                guard cursor.count <= 2000 else { throw ServerClientError.notFound }
                query.append(("cursor", cursor))
            }
            return Self.page(try await get("api/v2/catalog", query: query, as: SiloBrowseCards.self), posterPath: posterPath)
        case "show":
            var cards = try await get("api/v2/catalog/series/\(id)/seasons", as: SiloBrowseCards.self)
            for index in cards.items.indices { cards.items[index].type = "season" }
            return Self.page(cards, posterPath: posterPath)
        case "season":
            var cards = try await get("api/v2/catalog/items/\(id)/episodes", query: [("library_id", library)], as: SiloBrowseCards.self)
            for index in cards.items.indices { cards.items[index].type = "episode" }
            cards.page = nil
            return Self.page(cards, posterPath: posterPath)
        default:
            throw ServerClientError.notFound
        }
    }
}
