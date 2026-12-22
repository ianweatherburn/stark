import Foundation
import StarkCore

// Now Playing > Media: a row of movies or series, sorted by Silo's catalog. One read of the
// row's length, except shows by newest episode, which reads the newest episodes 100 at a time
// until it has enough series (at most 5 pages), so each card can say when its episode arrived.

/// `GET /api/v2/catalog` cards with the fields a Media row shows.
struct SiloShelfCards: Decodable {
    struct Card: Decodable {
        var content_id: String?
        var type: String?
        var title: String?
        var year: Int?
        var added_at: String?
        var release_date: String?
        var rating_tmdb: Double?
        var rating_imdb: Double?
        var poster_url: String?
        var series_id: String?
        var series_title: String?
        var series_poster_url: String?
        var season_number: Int?
        var episode_number: Int?
    }
    var items: [Card]
    var page: SiloHistoryPage.Page?
}

extension SiloClient {
    static let shelfEpisodePage = 100
    static let shelfEpisodePages = 5

    /// Silo's catalog sort field for a Media row.
    static func shelfSortField(_ sort: ShelfSort, descending: Bool) -> String {
        let field: String
        switch sort {
        case .lastEpisode: field = "latest_episode_added"
        case .added: field = "added_at"
        case .released: field = "release_date"
        case .rating: field = "rating_tmdb"
        }
        return descending ? "-" + field : field
    }

    public func shelf(kind: String, sort: ShelfSort, descending: Bool, limit: Int, posterPath: (String) -> String?) async throws -> [ShelfItem] {
        let shows = kind == "show"
        let sort = shows || sort != .lastEpisode ? sort : .added
        if shows, sort == .lastEpisode, descending {
            return try await newestEpisodeSeries(limit: limit, posterPath: posterPath)
        }
        let cards = try await get(
            "api/v2/catalog",
            query: [("type", shows ? "series" : "movie"), ("sort", Self.shelfSortField(sort, descending: descending)),
                    ("limit", String(limit)), ("skip_total", "true")],
            as: SiloShelfCards.self
        ).items
        return Array(cards.compactMap { Self.shelfItem($0, posterPath: posterPath) }.prefix(limit))
    }

    func newestEpisodeSeries(limit: Int, posterPath: (String) -> String?) async throws -> [ShelfItem] {
        var episodes: [SiloShelfCards.Card] = []
        var cursor: String?
        for _ in 0..<Self.shelfEpisodePages {
            var query = [("type", "episode"), ("sort", "-added_at"), ("limit", String(Self.shelfEpisodePage)), ("skip_total", "true")]
            if let cursor { query.append(("cursor", cursor)) }
            let page = try await get("api/v2/catalog", query: query, as: SiloShelfCards.self)
            episodes += page.items
            cursor = page.page?.has_more == true ? page.page?.next_cursor : nil
            if cursor == nil || Self.seriesFromEpisodes(episodes, posterPath: posterPath).count >= limit { break }
        }
        return Array(Self.seriesFromEpisodes(episodes, posterPath: posterPath).prefix(limit))
    }

    /// Each series once, at its newest episode, newest first.
    static func seriesFromEpisodes(_ episodes: [SiloShelfCards.Card], posterPath: (String) -> String?) -> [ShelfItem] {
        var seen: Set<String> = []
        var series: [ShelfItem] = []
        let dated = episodes.map { ($0, $0.added_at.flatMap(parseDate)) }.sorted { ($0.1 ?? .distantPast) > ($1.1 ?? .distantPast) }
        for (episode, added) in dated {
            guard let id = episode.series_id ?? episode.content_id else { continue }
            let key = episode.series_id ?? episode.series_title ?? id
            guard !seen.contains(key) else { continue }
            seen.insert(key)
            series.append(ShelfItem(
                id: id, kind: "show", title: episode.series_title ?? episode.title ?? "Untitled",
                posterPath: (episode.series_poster_url ?? episode.poster_url).flatMap { proxied($0, posterPath) },
                lastEpisodeAt: added, lastSeason: episode.season_number, lastEpisode: episode.episode_number
            ))
        }
        return series
    }

    static func shelfItem(_ card: SiloShelfCards.Card, posterPath: (String) -> String?) -> ShelfItem? {
        guard let id = card.content_id, card.type == "movie" || card.type == "series" else { return nil }
        return ShelfItem(
            id: id, kind: card.type == "series" ? "show" : "movie", title: card.title ?? "Untitled", year: card.year,
            posterPath: card.poster_url.flatMap { proxied($0, posterPath) },
            addedAt: card.added_at.flatMap(parseDate),
            releaseDate: card.release_date, rating: card.rating_tmdb ?? card.rating_imdb
        )
    }
}
