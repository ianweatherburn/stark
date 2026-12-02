import Foundation
import StarkCore

// Fix match for a Silo title (admin match endpoints): read what the scanner parsed, search the
// metadata providers, then apply the chosen provider ids.

struct SiloMatchHints: Decodable {
    var title: String?
    var year: Int?
}

struct SiloMatchCandidates: Decodable {
    struct Candidate: Decodable {
        var title: String?
        var year: Int?
        var overview: String?
        var match_score: Double?
        var image_url: String?
        var provider_ids: [String: String]?
        var sources: [String]?
    }
    var candidates: [Candidate]?
}

extension SiloClient {
    /// The movie or series to match: an episode matches through its series. The hint is what
    /// Silo's scanner parsed from the folder, or the title as it is now.
    public func matchTarget(_ contentID: String) async throws -> (id: String, hint: MatchHint) {
        guard Self.isSafeID(contentID) else { throw ServerClientError.notFound }
        var target = contentID
        var item = try await catalogItem(contentID)
        if item.type == "episode", let series = item.series_id, Self.isSafeID(series) {
            target = series
            item = try await catalogItem(series)
        }
        let response = try? await adminRequest("GET", "api/v2/admin/items/\(Self.pathPart(target))/match/hints")
        let hints = response.flatMap { try? JSONDecoder().decodeBody(SiloMatchHints.self, from: $0) }
        let title = hints?.title.flatMap { $0.isEmpty ? nil : $0 } ?? item.title ?? ""
        let year = hints?.year.flatMap { $0 > 0 ? $0 : nil } ?? item.year
        return (target, MatchHint(title: title, year: year))
    }

    public func matches(contentID: String, title: String, year: Int?) async throws -> [MatchOption] {
        guard Self.isSafeID(contentID) else { throw ServerClientError.notFound }
        var body: [String: Any] = ["title": title, "limit": 20]
        if let year { body["year"] = year }
        let response = try await adminRequest("POST", "api/v2/admin/items/\(Self.pathPart(contentID))/match/search", json: body)
        return Self.matches(from: try JSONDecoder().decodeBody(SiloMatchCandidates.self, from: response))
    }

    static func matches(from result: SiloMatchCandidates) -> [MatchOption] {
        (result.candidates ?? []).prefix(30).compactMap { candidate in
            guard let ids = candidate.provider_ids, !ids.isEmpty else { return nil }
            let score = candidate.match_score.map { Int(($0 <= 1 ? $0 * 100 : $0).rounded()) }
            let source = (candidate.sources?.first ?? ids.keys.sorted().first).map(Self.providerName)
            return MatchOption(title: candidate.title ?? "Untitled", year: candidate.year.flatMap { $0 > 0 ? $0 : nil }, summary: candidate.overview,
                               score: score.map { min(max($0, 0), 100) }, thumb: candidate.image_url, source: source, apply: ids)
        }
    }

    static func providerName(_ key: String) -> String {
        switch key.lowercased() {
        case "tmdb": return "TMDb"
        case "tvdb": return "TVDB"
        case "imdb": return "IMDb"
        default: return key
        }
    }

    public func applyMatch(contentID: String, providerIDs: [String: String]) async throws {
        guard Self.isSafeID(contentID), !providerIDs.isEmpty else { throw ServerClientError.notFound }
        _ = try await adminRequest("POST", "api/v2/admin/items/\(Self.pathPart(contentID))/match/apply", json: ["provider_ids": providerIDs])
    }
}
