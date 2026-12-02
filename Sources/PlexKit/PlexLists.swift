import Foundation
import StarkCore

// Your Plex Watchlist and the collections in a Plex library.
//
// The Watchlist lives on plex.tv (the Discover service), not on the server: it belongs to the
// account and holds movies and shows by their Plex id (the last part of a `plex://` guid). A
// title matched with an older agent has no such id and can't go on the Watchlist.
//
// Collections live on the server, in one library each. Stark only offers regular (manual)
// collections: a smart collection fills itself from its filter.

/// A title's ids, as the server lists them.
public struct PlexItemKeys: Sendable, Equatable {
    public var ratingKey: String
    public var type: String
    public var title: String
    public var guid: String?
    public var librarySection: String?
    public var parentRatingKey: String?
    public var parentTitle: String?
    public var parentIndex: Int?
    public var grandparentRatingKey: String?
    public var grandparentTitle: String?
    public var grandparentGuid: String?
    public var parentGuid: String?
    /// The titles of the collections the title is in.
    public var collections: [String]

    public init(ratingKey: String, type: String, title: String, guid: String? = nil, librarySection: String? = nil, parentRatingKey: String? = nil,
                parentTitle: String? = nil, parentIndex: Int? = nil, grandparentRatingKey: String? = nil, grandparentTitle: String? = nil,
                grandparentGuid: String? = nil, parentGuid: String? = nil, collections: [String] = []) {
        self.ratingKey = ratingKey
        self.type = type
        self.title = title
        self.guid = guid
        self.librarySection = librarySection
        self.parentRatingKey = parentRatingKey
        self.parentTitle = parentTitle
        self.parentIndex = parentIndex
        self.grandparentRatingKey = grandparentRatingKey
        self.grandparentTitle = grandparentTitle
        self.grandparentGuid = grandparentGuid
        self.parentGuid = parentGuid
        self.collections = collections
    }
}

/// A collection in a Plex library.
public struct PlexCollection: Sendable, Equatable {
    public var ratingKey: String
    public var title: String
    public var thumb: String?
    public var smart: Bool
    /// What the collection holds: movie, show, season or episode. Nil when Plex doesn't say.
    public var subtype: String?
    public var count: Int?
}

struct PlexKeysEnvelope: Decodable {
    struct Container: Decodable {
        var Metadata: [Item]?
        var totalSize: Lenient<Int>?
        var size: Lenient<Int>?
    }
    struct Tag: Decodable {
        var tag: String?
    }
    struct Item: Decodable {
        var ratingKey: String?
        var type: String?
        var title: String?
        var guid: String?
        var librarySectionID: Lenient<Int>?
        var parentRatingKey: String?
        var parentTitle: String?
        var parentIndex: Lenient<Int>?
        var parentGuid: String?
        var grandparentRatingKey: String?
        var grandparentTitle: String?
        var grandparentGuid: String?
        var thumb: String?
        var smart: Lenient<Bool>?
        var subtype: String?
        var childCount: Lenient<Int>?
        var Collection: [Tag]?
    }
    var MediaContainer: Container
}

extension PlexMediaServerClient {
    /// The ids of many titles in one read per 50 (`/library/metadata/1,2,3`).
    public func itemKeys(_ ratingKeys: [String]) async throws -> [PlexItemKeys] {
        let keys = Array(Set(ratingKeys.filter(Self.isRatingKey))).sorted()
        var found: [PlexItemKeys] = []
        var start = 0
        while start < keys.count {
            let chunk = keys[start..<min(keys.count, start + 50)]
            start += 50
            let items = try await get("library/metadata/\(chunk.joined(separator: ","))", query: [], as: PlexKeysEnvelope.self, timeout: .seconds(15))
                .MediaContainer.Metadata ?? []
            found += items.compactMap(Self.keys)
        }
        return found
    }

    static func keys(_ item: PlexKeysEnvelope.Item) -> PlexItemKeys? {
        guard let key = item.ratingKey, let type = item.type else { return nil }
        return PlexItemKeys(
            ratingKey: key, type: type, title: item.title ?? "Untitled", guid: item.guid,
            librarySection: item.librarySectionID?.value.map(String.init), parentRatingKey: item.parentRatingKey, parentTitle: item.parentTitle,
            parentIndex: item.parentIndex?.value, grandparentRatingKey: item.grandparentRatingKey, grandparentTitle: item.grandparentTitle,
            grandparentGuid: item.grandparentGuid, parentGuid: item.parentGuid, collections: (item.Collection ?? []).compactMap(\.tag)
        )
    }

    /// The regular and smart collections in a library.
    public func collections(section: String) async throws -> [PlexCollection] {
        guard Self.isRatingKey(section) else { throw ServerClientError.notFound }
        var all: [PlexCollection] = []
        var start = 0
        repeat {
            let container = try await get(
                "library/sections/\(section)/collections",
                query: [("X-Plex-Container-Start", String(start)), ("X-Plex-Container-Size", "200")],
                as: PlexKeysEnvelope.self, timeout: .seconds(20)
            ).MediaContainer
            let page = container.Metadata ?? []
            all += page.compactMap { item in
                guard let key = item.ratingKey, Self.isRatingKey(key) else { return nil }
                return PlexCollection(ratingKey: key, title: item.title ?? "Collection", thumb: item.thumb, smart: item.smart?.value ?? false,
                                      subtype: item.subtype, count: item.childCount?.value)
            }
            if page.count < 200 { break }
            start += 200
        } while start < 2000
        return all
    }

    /// The address Plex uses for a title in a collection call.
    static func itemURI(machineIdentifier: String, ratingKey: String) -> String {
        "server://\(machineIdentifier)/com.plexapp.plugins.library/library/metadata/\(ratingKey)"
    }

    static func isMachineIdentifier(_ value: String) -> Bool {
        (1...100).contains(value.count) && value.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
    }

    /// Adds a title to a regular collection, as Plex Web does.
    public func addToCollection(_ collection: String, ratingKey: String, machineIdentifier: String) async throws {
        guard Self.isRatingKey(collection), Self.isRatingKey(ratingKey), Self.isMachineIdentifier(machineIdentifier) else { throw ServerClientError.notFound }
        try await collectionCall("PUT", "library/collections/\(collection)/items",
                       query: [URLQueryItem(name: "uri", value: Self.itemURI(machineIdentifier: machineIdentifier, ratingKey: ratingKey))])
    }

    /// Takes a title out of a collection.
    public func removeFromCollection(_ collection: String, ratingKey: String) async throws {
        guard Self.isRatingKey(collection), Self.isRatingKey(ratingKey) else { throw ServerClientError.notFound }
        try await collectionCall("DELETE", "library/collections/\(collection)/children/\(ratingKey)")
    }

    /// Makes a regular collection in a library holding one title. `type` is Plex's number for
    /// what it holds: 1 movie, 2 show, 3 season.
    public func createCollection(title: String, section: String, type: Int, ratingKey: String, machineIdentifier: String) async throws {
        guard Self.isRatingKey(section), Self.isRatingKey(ratingKey), Self.isMachineIdentifier(machineIdentifier), [1, 2, 3, 4].contains(type) else {
            throw ServerClientError.notFound
        }
        try await collectionCall("POST", "library/collections", query: [
            URLQueryItem(name: "type", value: String(type)),
            URLQueryItem(name: "title", value: String(title.prefix(200))),
            URLQueryItem(name: "smart", value: "0"),
            URLQueryItem(name: "sectionId", value: section),
            URLQueryItem(name: "uri", value: Self.itemURI(machineIdentifier: machineIdentifier, ratingKey: ratingKey)),
        ])
    }

    /// Plex's number for a type of title, for a new collection.
    public static func typeNumber(_ type: String) -> Int? {
        switch type {
        case "movie": 1
        case "show": 2
        case "season": 3
        case "episode": 4
        default: nil
        }
    }

    private func collectionCall(_ method: String, _ path: String, query: [URLQueryItem] = []) async throws {
        var components = URLComponents(url: baseURL.appending(path: path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty { components.queryItems = query }
        // URLComponents leaves ":" and "/" in a query value as they are; Plex reads them that way too.
        let response = try await transport.send(HTTPRequestData(method: method, url: components.url!, headers: identity.headers(token: token), timeout: .seconds(15)))
        try ServerClientError.check(response)
    }
}

// MARK: Watchlist (plex.tv)

public enum PlexWatchlist {
    public static let discover = URL(string: "https://discover.provider.plex.tv")!

    /// The Plex id in a `plex://movie/5d7768…` or `plex://show/…` guid; nil for other agents and
    /// for seasons and episodes, which the Watchlist doesn't take.
    public static func plexID(guid: String?) -> String? {
        guard let guid else { return nil }
        let id: String
        if guid.hasPrefix("plex://movie/") { id = String(guid.dropFirst("plex://movie/".count)) }
        else if guid.hasPrefix("plex://show/") { id = String(guid.dropFirst("plex://show/".count)) }
        else { return nil }
        guard (1...64).contains(id.count), id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else { return nil }
        return id
    }
}

extension PlexTVClient {
    /// The guids on the account's Watchlist.
    public func watchlistGuids(token: String, max: Int = 5000) async throws -> Set<String> {
        var guids: Set<String> = []
        var start = 0
        let size = 100
        while start < max {
            var components = URLComponents(url: PlexWatchlist.discover.appending(path: "library/sections/watchlist/all"), resolvingAgainstBaseURL: false)!
            components.queryItems = [
                URLQueryItem(name: "includeFields", value: "guid,type,title"),
                URLQueryItem(name: "X-Plex-Container-Start", value: String(start)),
                URLQueryItem(name: "X-Plex-Container-Size", value: String(size)),
            ]
            let response = try await transport.send(HTTPRequestData(url: components.url!, headers: identity.headers(token: token), timeout: .seconds(15)))
            try ServerClientError.check(response)
            let container = try JSONDecoder().decodeBody(PlexKeysEnvelope.self, from: response).MediaContainer
            let page = container.Metadata ?? []
            for item in page { if let guid = item.guid { guids.insert(guid) } }
            let total = container.totalSize?.value
            start += size
            if page.isEmpty || page.count < size || (total.map { start >= $0 } ?? false) { break }
        }
        return guids
    }

    /// Puts a title on the account's Watchlist, or takes it off.
    public func setWatchlisted(plexID: String, on: Bool, token: String) async throws {
        guard PlexWatchlist.plexID(guid: "plex://movie/\(plexID)") == plexID else { throw ServerClientError.notFound }
        var components = URLComponents(
            url: PlexWatchlist.discover.appending(path: on ? "actions/addToWatchlist" : "actions/removeFromWatchlist"), resolvingAgainstBaseURL: false
        )!
        components.queryItems = [URLQueryItem(name: "ratingKey", value: plexID)]
        let response = try await transport.send(HTTPRequestData(method: "PUT", url: components.url!, headers: identity.headers(token: token), timeout: .seconds(15)))
        try ServerClientError.check(response)
    }
}
