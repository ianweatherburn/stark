import Foundation
import StarkCore

// Fix match for a Plex title: the same calls as Plex Web's "Fix Match…" (search the library's
// agent with a title and year, then match to the chosen result).

struct PlexMatchEnvelope: Decodable {
    struct Container: Decodable {
        var SearchResult: [Result]?
    }
    struct Result: Decodable {
        var guid: String?
        var name: String?
        var year: Lenient<Int>?
        var score: Lenient<Int>?
        var thumb: String?
        var summary: String?
    }
    var MediaContainer: Container
}

extension PlexMediaServerClient {
    /// The movie or show to match: an episode or season matches through its show.
    public func matchTarget(_ ratingKey: String) async throws -> (id: String, hint: MatchHint) {
        let item = try await libraryItem(ratingKey: ratingKey)
        if item.type == "episode" || item.type == "season" {
            let show = item.type == "episode" ? item.grandparentRatingKey : item.parentRatingKey
            if let show, Self.isRatingKey(show) {
                let parent = try await libraryItem(ratingKey: show)
                return (show, MatchHint(title: parent.title ?? "", year: parent.year?.value))
            }
        }
        return (ratingKey, MatchHint(title: item.title ?? "", year: item.year?.value))
    }

    public func matches(ratingKey: String, title: String, year: Int?) async throws -> [MatchOption] {
        guard Self.isRatingKey(ratingKey) else { throw ServerClientError.notFound }
        var components = URLComponents(url: baseURL.appending(path: "library/metadata/\(ratingKey)/matches"), resolvingAgainstBaseURL: false)!
        var query = [URLQueryItem(name: "manual", value: "1"), URLQueryItem(name: "title", value: title)]
        if let year { query.append(URLQueryItem(name: "year", value: String(year))) }
        components.queryItems = query
        let response = try await transport.send(HTTPRequestData(url: components.url!, headers: identity.headers(token: token), timeout: .seconds(30)))
        try ServerClientError.check(response)
        return Self.matches(from: try JSONDecoder().decodeBody(PlexMatchEnvelope.self, from: response))
    }

    static func matches(from envelope: PlexMatchEnvelope) -> [MatchOption] {
        (envelope.MediaContainer.SearchResult ?? []).prefix(30).compactMap { result in
            guard let guid = result.guid, !guid.isEmpty, let name = result.name else { return nil }
            var apply = ["guid": guid, "name": name]
            if let year = result.year?.value { apply["year"] = String(year) }
            return MatchOption(title: name, year: result.year?.value, summary: result.summary, score: result.score?.value,
                               thumb: result.thumb, source: Self.matchSource(guid), apply: apply)
        }
    }

    static func matchSource(_ guid: String) -> String? {
        if guid.hasPrefix("plex://") { return "Plex" }
        if guid.contains("themoviedb") || guid.hasPrefix("tmdb://") { return "TMDb" }
        if guid.contains("thetvdb") || guid.hasPrefix("tvdb://") { return "TVDB" }
        if guid.contains("imdb") { return "IMDb" }
        return nil
    }

    public func applyMatch(ratingKey: String, apply: [String: String]) async throws {
        guard Self.isRatingKey(ratingKey), let guid = apply["guid"] else { throw ServerClientError.notFound }
        var components = URLComponents(url: baseURL.appending(path: "library/metadata/\(ratingKey)/match"), resolvingAgainstBaseURL: false)!
        var query = [URLQueryItem(name: "guid", value: guid)]
        if let name = apply["name"] { query.append(URLQueryItem(name: "name", value: name)) }
        if let year = apply["year"] { query.append(URLQueryItem(name: "year", value: year)) }
        components.queryItems = query
        let response = try await transport.send(HTTPRequestData(method: "PUT", url: components.url!, headers: identity.headers(token: token), timeout: .seconds(30)))
        try ServerClientError.check(response)
    }
}
