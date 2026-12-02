import Foundation
import StarkCore

// Star ratings on Plex. A rating belongs to the account whose token sets it, so Stark rates as the
// server owner (the token it signs in with). Plex keeps 0 to 10: five stars with half stars.

public enum PlexRatings {
    /// Plex's 0 to 10 as Stark's 1 to 10, nil when unrated.
    public static func stars(_ value: Double?) -> Int? {
        guard let value, value > 0 else { return nil }
        return min(10, max(1, Int(value.rounded())))
    }
}

/// A title the server owner has rated.
public struct PlexRatedItem: Sendable, Equatable {
    public var ratingKey: String
    public var type: String
    public var title: String
    public var showTitle: String?
    public var season: Int?
    public var episode: Int?
    public var year: Int?
    public var poster: String?
    public var rating: Int
    public var ratedAt: Date?
}

extension PlexMediaServerClient {
    /// Sets the owner's rating of a title, 1 to 10, or clears it with nil.
    public func rate(ratingKey: String, rating: Int?) async throws {
        guard Self.isRatingKey(ratingKey) else { throw ServerClientError.notFound }
        var components = URLComponents(url: baseURL.appending(path: ":/rate"), resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "key", value: ratingKey),
            URLQueryItem(name: "identifier", value: "com.plexapp.plugins.library"),
            // -1 removes the rating, as Plex Web does.
            URLQueryItem(name: "rating", value: rating.map { String(min(10, max(1, $0))) } ?? "-1"),
        ]
        let response = try await transport.send(HTTPRequestData(method: "PUT", url: components.url!, headers: identity.headers(token: token), timeout: .seconds(10)))
        try ServerClientError.check(response)
    }

    /// Every movie, show, season and episode the owner has rated, read once a day. Each library is listed
    /// best rated first and reading stops at the first unrated title, so only the rated part of
    /// each library is read.
    public func ratedItems(maxPerType: Int = 5000) async throws -> [PlexRatedItem] {
        let sections = try await get("library/sections", query: [], as: PlexSectionsEnvelope.self).MediaContainer.Directory ?? []
        var found: [PlexRatedItem] = []
        for section in sections {
            guard let key = section.key, key.allSatisfy(\.isNumber) else { continue }
            let types: [Int] = switch section.type {
            case "movie": [1]
            case "show": [2, 3, 4]
            default: []
            }
            for type in types {
                var start = 0
                let size = 200
                reading: while start < maxPerType {
                    let page = try await get(
                        "library/sections/\(key)/all",
                        query: [
                            ("type", String(type)), ("sort", "userRating:desc"),
                            ("X-Plex-Container-Start", String(start)), ("X-Plex-Container-Size", String(size)),
                        ],
                        as: PlexItemEnvelope.self
                    ).MediaContainer.Metadata ?? []
                    for item in page {
                        guard let rated = Self.rated(item) else { break reading }
                        found.append(rated)
                    }
                    if page.count < size { break }
                    start += size
                }
            }
        }
        return found
    }

    static func rated(_ item: PlexLibraryItem) -> PlexRatedItem? {
        guard let key = item.ratingKey, let rating = PlexRatings.stars(item.userRating?.value) else { return nil }
        let isEpisode = item.type == "episode", isSeason = item.type == "season"
        return PlexRatedItem(
            ratingKey: key, type: item.type ?? "movie", title: item.title ?? "Untitled",
            showTitle: isEpisode ? item.grandparentTitle : isSeason ? item.parentTitle : nil,
            season: isEpisode ? item.parentIndex?.value : isSeason ? item.index?.value : nil, episode: isEpisode ? item.index?.value : nil,
            year: item.year?.value,
            poster: isEpisode ? (item.grandparentThumb ?? item.parentThumb ?? item.thumb) : isSeason ? (item.thumb ?? item.parentThumb) : item.thumb,
            rating: rating,
            ratedAt: item.lastRatedAt?.value.map { Date(timeIntervalSince1970: TimeInterval($0)) }
        )
    }
}
