import Foundation
import StarkCore

// Star ratings and avatars on Silo. A rating belongs to a household profile, named in the
// X-Profile-Id header; Stark acts as the key owner's primary profile. Silo keeps 1 to 10: five stars
// with half stars (7 is 3.5 stars). Silo offers no way to read other people's ratings.

struct SiloRatingsPage: Decodable {
    struct Entry: Decodable {
        var item_id: String
        var rating: Int
        var rated_at: String?
    }
    var items: [Entry]
    var page: SiloHistoryPage.Page?
}

struct SiloProfilesPage: Decodable {
    struct Profile: Decodable {
        var id: String?
        var name: String?
        var is_primary: Bool?
        var avatar_url: String?
    }
    var items: [Profile]?
}

/// A title the key owner's profile has rated.
public struct SiloRating: Sendable, Equatable {
    public var itemID: String
    public var rating: Int
    public var ratedAt: Date?
}

/// The facts Stark keeps about a rated title.
public struct SiloRatedTitle: Sendable, Equatable {
    public var type: String?
    public var title: String
    public var showTitle: String?
    public var season: Int?
    public var episode: Int?
    public var year: Int?
}

extension SiloClient {
    /// Sets the key owner's rating of a title, 1 to 10, or clears it with nil.
    public func rate(contentID: String, rating: Int?) async throws {
        guard Self.isSafeID(contentID) else { throw ServerClientError.notFound }
        let path = "api/v2/ratings/\(Self.pathPart(contentID))"
        // Ratings belong to a household profile, and Silo refuses (422) a request that names none.
        let profile: [(name: String, value: String)] = try await profileID().map { [("X-Profile-Id", $0)] } ?? []
        var request = HTTPRequestData(method: rating == nil ? "DELETE" : "PUT", url: baseURL.appending(path: path),
                                      headers: authHeaders() + profile, timeout: .seconds(15))
        if let rating {
            request.headers.append(("Content-Type", "application/json"))
            request.body = try JSONSerialization.data(withJSONObject: ["rating": min(10, max(1, rating))])
        }
        let response = try await transport.send(request)
        // Pass on Silo's own reason for any refusal, so the page can show it.
        if (400..<500).contains(response.status) {
            if let problem = try? JSONSerialization.jsonObject(with: response.body) as? [String: Any] {
                let error = problem["error"] as? [String: Any]
                let text = (problem["detail"] as? String) ?? (problem["title"] as? String) ?? (error?["message"] as? String) ?? (problem["message"] as? String)
                if let text, !text.isEmpty { throw ServerClientError.refused(response.status, String(text.prefix(300))) }
            }
        }
        try ServerClientError.check(response)
    }

    /// Every rating of the key owner's profile, most recently rated first.
    public func ratings(max: Int = 5000) async throws -> [SiloRating] {
        var all: [SiloRating] = []
        var cursor: String?
        repeat {
            var query = [("limit", "200")]
            if let cursor { query.append(("cursor", cursor)) }
            let page = try await get("api/v2/ratings", query: query, as: SiloRatingsPage.self)
            all += page.items.compactMap { entry in
                guard (1...10).contains(entry.rating), Self.isSafeID(entry.item_id) else { return nil }
                return SiloRating(itemID: entry.item_id, rating: entry.rating, ratedAt: entry.rated_at.flatMap(Self.parseDate))
            }
            cursor = page.page?.has_more == true ? page.page?.next_cursor : nil
        } while cursor != nil && all.count < max
        return all
    }

    /// The title, show, season and episode of a catalog item.
    public func ratedTitle(contentID: String) async throws -> SiloRatedTitle {
        let item = try await catalogItem(contentID)
        let isEpisode = item.type == "episode", isSeason = item.type == "season"
        return SiloRatedTitle(
            type: item.type == "series" ? "show" : item.type, title: item.title ?? "Untitled",
            showTitle: isEpisode || isSeason ? item.series_title : nil,
            season: isEpisode || isSeason ? item.season_number : nil, episode: isEpisode ? item.episode_number : nil, year: item.year
        )
    }

    /// The avatar of an account's primary profile, as a path on the Silo server, or nil.
    public func avatarPath(userID: String) async throws -> String? {
        guard Self.isSafeID(userID) else { return nil }
        let response = try await adminRequest("GET", "api/v2/admin/users/\(Self.pathPart(userID))/profiles")
        let profiles = try JSONDecoder().decodeBody(SiloProfilesPage.self, from: response).items ?? []
        let profile = profiles.first { $0.is_primary == true } ?? profiles.first
        guard let url = profile?.avatar_url, !url.isEmpty else { return nil }
        return Self.serverPath(url, host: baseURL.host())
    }

    /// A path on this Silo server from an absolute or relative URL; nil for another host.
    static func serverPath(_ url: String, host: String?) -> String? {
        if url.hasPrefix("/") { return url.hasPrefix("//") ? nil : url }
        guard let parsed = URL(string: url), let found = parsed.host(), found == host else { return nil }
        return parsed.path() + (parsed.query().map { "?\($0)" } ?? "")
    }

    /// Reads an avatar image on the Silo server, with Stark's key.
    public func avatarImage(path: String) async throws -> HTTPResponseData {
        guard path.hasPrefix("/"), !path.hasPrefix("//"), !path.contains("..") else { throw ServerClientError.notFound }
        var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false)!
        let parts = path.split(separator: "?", maxSplits: 1)
        components.path = String(parts[0])
        if parts.count > 1 { components.percentEncodedQuery = String(parts[1]) }
        guard let url = components.url else { throw ServerClientError.notFound }
        let response = try await transport.send(HTTPRequestData(url: url, headers: authHeaders(accept: "image/*"), timeout: .seconds(10)))
        try ServerClientError.check(response)
        return response
    }
}
