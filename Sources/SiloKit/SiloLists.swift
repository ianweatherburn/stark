import Foundation
import StarkCore

// Your Silo Favorites and the collections in a Silo library.
//
// Favorites belong to a household profile; Stark acts as the key owner's primary profile, as it
// does for ratings. Collections are the server's (admin) collections: Stark offers only manual
// ones, since smart and imported (TMDB, MDBList) collections fill themselves. Silo keeps movies
// and shows in collections and Favorites; a season or an episode isn't a catalog title there.

/// A title's ids, from the admin catalog.
public struct SiloItemFacts: Sendable, Equatable {
    public var id: String
    /// movie, series or episode.
    public var type: String
    public var title: String
    public var seriesID: String?
    public var seriesTitle: String?
    public var libraryIDs: [String]

    public init(id: String, type: String, title: String, seriesID: String? = nil, seriesTitle: String? = nil, libraryIDs: [String] = []) {
        self.id = id
        self.type = type
        self.title = title
        self.seriesID = seriesID
        self.seriesTitle = seriesTitle
        self.libraryIDs = libraryIDs
    }
}

/// A collection in a Silo library.
public struct SiloCollection: Sendable, Equatable {
    public var id: String
    public var title: String
    public var posterURL: String?
    public var count: Int?
    /// Manual: Stark can add and remove titles.
    public var manual: Bool
}

struct SiloFactsPage: Decodable {
    struct Item: Decodable {
        var content_id: String?
        var type: String?
        var title: String?
        var series_id: String?
        var series_title: String?
        var library_ids: [String]?
    }
    var items: [Item]
}

struct SiloIDPage: Decodable {
    struct Item: Decodable {
        var content_id: String?
    }
    var items: [Item]
    var page: SiloHistoryPage.Page?
}

struct SiloAdminCollections: Decodable {
    struct Collection: Decodable {
        var id: String?
        var title: String?
        var poster_url: String?
        var item_count: Int?
        var collection_type: String?
        var management_mode: String?
        var source_url: String?
        var library_id: String?
        var library_ids: [String]?
    }
    var items: [Collection]?
}

struct SiloItemCollections: Decodable {
    struct Card: Decodable {
        var id: String?
        var source: String?
    }
    var items: [Card]?
}

extension SiloClient {
    /// The ids of many titles, 200 to a read.
    public func itemFacts(_ ids: [String]) async throws -> [SiloItemFacts] {
        let wanted = Array(Set(ids.filter(Self.isSafeID))).sorted()
        var found: [SiloItemFacts] = []
        var start = 0
        while start < wanted.count {
            let chunk = wanted[start..<min(wanted.count, start + 200)]
            start += 200
            let query = chunk.map { ("content_ids", $0) } + [("limit", "200")]
            let page = try await get("api/v2/admin/catalog/items", query: query, as: SiloFactsPage.self)
            found += page.items.compactMap { item in
                guard let id = item.content_id, let type = item.type else { return nil }
                return SiloItemFacts(id: id, type: type, title: item.title ?? "Untitled", seriesID: item.series_id.flatMap { Self.isSafeID($0) ? $0 : nil },
                                     seriesTitle: item.series_title, libraryIDs: item.library_ids ?? [])
            }
        }
        return found
    }

    /// The ids of the key owner's Favorites.
    public func favoriteIDs(max: Int = 5000) async throws -> Set<String> {
        var ids: Set<String> = []
        var cursor: String?
        repeat {
            var query = [("limit", "200"), ("poster_width", "1")]
            if let cursor { query.append(("cursor", cursor)) }
            let page = try await get("api/v2/favorites", query: query, as: SiloIDPage.self)
            for item in page.items { if let id = item.content_id { ids.insert(id) } }
            cursor = page.page?.has_more == true ? page.page?.next_cursor : nil
        } while cursor != nil && ids.count < max
        return ids
    }

    /// Adds a title to the key owner's Favorites, or takes it off.
    public func setFavorite(contentID: String, on: Bool) async throws {
        guard Self.isSafeID(contentID) else { throw ServerClientError.notFound }
        _ = try await adminRequest(on ? "PUT" : "DELETE", "api/v2/favorites/\(Self.pathPart(contentID))", headers: try await profileHeader())
    }

    /// The server collections in a library: manual ones can take titles.
    public func collections(library: String) async throws -> [SiloCollection] {
        guard Self.isSafeID(library) else { throw ServerClientError.notFound }
        let response = try await adminRequest("GET", "api/v2/admin/collections", query: [URLQueryItem(name: "library_id", value: library)],
                                               headers: try await profileHeader())
        let list = try JSONDecoder().decodeBody(SiloAdminCollections.self, from: response).items ?? []
        return list.compactMap { collection in
            guard let id = collection.id, Self.isSafeID(id) else { return nil }
            if let only = collection.library_id, !only.isEmpty, only != library, !(collection.library_ids ?? []).contains(library) { return nil }
            return SiloCollection(id: id, title: collection.title ?? "Collection", posterURL: collection.poster_url.flatMap { $0.isEmpty ? nil : $0 },
                                  count: collection.item_count, manual: Self.isManual(collection))
        }
    }

    static func isManual(_ collection: SiloAdminCollections.Collection) -> Bool {
        let type = (collection.collection_type ?? "manual").lowercased()
        let mode = (collection.management_mode ?? "manual").lowercased()
        return (type.isEmpty || type == "manual") && (mode.isEmpty || mode == "manual") && (collection.source_url ?? "").isEmpty
    }

    /// The ids of the server collections a title is in.
    public func collectionIDs(containing contentID: String) async throws -> Set<String> {
        guard Self.isSafeID(contentID) else { throw ServerClientError.notFound }
        let found = try await get("api/v2/catalog/items/\(Self.pathPart(contentID))/collections", query: [("poster_width", "1")], as: SiloItemCollections.self)
        return Set((found.items ?? []).compactMap { card in card.source == "user" ? nil : card.id })
    }

    /// Adds a title to a manual collection, or takes it out.
    public func setInCollection(_ collection: String, contentID: String, on: Bool) async throws {
        guard Self.isSafeID(collection), Self.isSafeID(contentID) else { throw ServerClientError.notFound }
        _ = try await adminRequest(on ? "PUT" : "DELETE", "api/v2/admin/collections/\(Self.pathPart(collection))/items/\(Self.pathPart(contentID))",
                                   headers: try await profileHeader())
    }

    /// Makes a manual collection in a library and returns its id.
    public func createCollection(title: String, library: String) async throws -> String {
        guard Self.isSafeID(library) else { throw ServerClientError.notFound }
        let response = try await adminRequest("POST", "api/v2/admin/collections",
                                               json: ["title": String(title.prefix(200)), "collection_type": "manual", "library_id": library],
                                               headers: try await profileHeader())
        struct Created: Decodable { var id: String? }
        guard let id = try JSONDecoder().decodeBody(Created.self, from: response).id, Self.isSafeID(id) else {
            throw ServerClientError.invalidResponse("Silo didn't say which collection it made.")
        }
        return id
    }

    private func profileHeader() async throws -> [(name: String, value: String)] {
        try await profileID().map { [("X-Profile-Id", $0)] } ?? []
    }
}

extension SiloClient {
    /// Stark's address for an image on the Silo server; nil for an image elsewhere.
    public static func posterPath(_ url: String, posterPath: (String) -> String?) -> String? {
        proxied(url, posterPath)
    }
}
