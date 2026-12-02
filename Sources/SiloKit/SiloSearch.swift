import Foundation
import StarkCore

// Search Silo's whole catalog: movies, series and episodes in one query.

extension SiloClient {
    public func search(_ text: String, limit: Int = 30, posterPath: (String) -> String?) async throws -> [SearchHit] {
        let cards = try await get("api/v2/catalog", query: [("q", text), ("type", "video_with_episodes"), ("limit", String(limit)), ("skip_total", "true")],
                                  as: SiloBrowseCards.self)
        return Self.searchHits(cards, posterPath: posterPath)
    }

    static func searchHits(_ cards: SiloBrowseCards, posterPath: (String) -> String?) -> [SearchHit] {
        cards.items.compactMap { card -> SearchHit? in
            guard let id = card.content_id else { return nil }
            let kind: String
            switch card.type {
            case "movie": kind = "movie"
            case "series": kind = "show"
            case "episode": kind = "episode"
            default: return nil
            }
            let episode = kind == "episode"
            let code = card.season_number.flatMap { season in card.episode_number.map { "S\(season) · E\($0)" } }
            let subtitle = episode ? [card.series_title, code].compactMap { $0 }.joined(separator: " · ") : nil
            let image = episode ? (card.series_poster_url ?? card.poster_url) : card.poster_url
            return SearchHit(id: id, kind: kind, title: card.title ?? "Untitled", subtitle: subtitle?.isEmpty == true ? nil : subtitle,
                             year: card.year, posterPath: image.flatMap { proxied($0, posterPath) })
        }
    }
}
