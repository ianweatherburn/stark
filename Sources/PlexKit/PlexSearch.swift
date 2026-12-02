import Foundation
import StarkCore

// Search every Plex library at once: `/hubs/search`, the endpoint Plex Web's search box uses.

struct PlexSearchEnvelope: Decodable {
    struct Container: Decodable {
        var Hub: [Hub]?
    }
    struct Hub: Decodable {
        var type: String?
        var Metadata: [PlexLibraryItem]?
    }
    var MediaContainer: Container
}

extension PlexMediaServerClient {
    public func search(_ text: String, limit: Int = 10, posterPath: (String) -> String?) async throws -> [SearchHit] {
        let envelope = try await get("hubs/search", query: [("query", text), ("limit", String(limit)), ("includeCollections", "0")],
                                     as: PlexSearchEnvelope.self, timeout: .seconds(10))
        return Self.searchHits(envelope, posterPath: posterPath)
    }

    static func searchHits(_ envelope: PlexSearchEnvelope, posterPath: (String) -> String?) -> [SearchHit] {
        let order = ["movie": 0, "show": 1, "episode": 2]
        return (envelope.MediaContainer.Hub ?? [])
            .filter { order[$0.type ?? ""] != nil }
            .sorted { order[$0.type ?? ""]! < order[$1.type ?? ""]! }
            .flatMap { hub in
                (hub.Metadata ?? []).compactMap { item -> SearchHit? in
                    guard let key = item.ratingKey, let type = item.type, order[type] != nil else { return nil }
                    let episode = type == "episode"
                    let code = item.parentIndex?.value.flatMap { season in item.index?.value.map { "S\(season) · E\($0)" } }
                    let subtitle = episode ? [item.grandparentTitle, code].compactMap { $0 }.joined(separator: " · ") : nil
                    let image = episode ? (item.grandparentThumb ?? item.thumb) : item.thumb
                    return SearchHit(id: key, kind: type, title: item.title ?? "Untitled", subtitle: subtitle?.isEmpty == true ? nil : subtitle,
                                     year: item.year?.value, library: item.librarySectionTitle, posterPath: image.flatMap(posterPath))
                }
            }
    }
}
