import Foundation
import Hummingbird
import Logging
import PlexKit
import SiloKit
import StarkCore

// The heart (your Plex Watchlist or Silo Favorites) and Add to Collection, on titles across Stark.
//
// The heart acts as whoever is using Stark: the owner's account, or a Stark user's own (from their
// sign-in), so it changes your Watchlist or Favorites, never someone else's. Collections are shared
// by everyone on the server and change through the owner's account. Plex's Watchlist and Silo's Favorites take movies and shows only, so the heart on
// a season or an episode stands for its show.
//
// Load on the servers: a page asks about all its titles at once. Stark reads each title's ids once
// (Plex: one read per 50 titles; Silo: one per 200) and keeps them while it runs, and reads your
// whole Watchlist or Favorites list at most once every 10 minutes, and only while a page asks.
// The collection list is read only when you open it.

/// Something a heart or a collection acts on.
struct ListTarget: Codable, Sendable, Equatable {
    var id: String
    /// movie, show or season.
    var kind: String
    var title: String
}

struct ListLookupItem: Codable, Sendable {
    var itemID: String
    /// What the heart acts on (the title, or an episode's or season's show); nil when the title
    /// can't go on the list.
    var favorite: ListTarget?
    var isFavorite: Bool
    /// What Add to Collection can act on: the title, or for an episode its show (and on Plex its season).
    var collect: [ListTarget]
}

struct ListLookupRequest: Decodable {
    var items: [String]
}

struct ListLookupResponse: ResponseCodable {
    /// "watchlist" (Plex) or "favorites" (Silo).
    var list: String
    var items: [ListLookupItem]
}

struct FavoriteRequest: Decodable {
    var on: Bool
}

struct FavoriteResponse: ResponseCodable {
    var itemID: String
    var isFavorite: Bool
}

struct CollectionChoice: Codable, Sendable {
    var id: String
    var title: String
    var poster: String?
    var count: Int?
    var member: Bool
}

struct CollectionsResponse: ResponseCodable {
    var itemID: String
    var kind: String
    var title: String
    var collections: [CollectionChoice]
}

struct NewCollectionRequest: Decodable {
    var title: String
}

actor ListsCenter {
    let servers: ServerManager
    let board: StatusBoard
    let alerts: AlertCenter
    let userClients: UserClients
    let logger: Logger

    static let listLifetime: TimeInterval = 600
    static let cacheLimit = 20000

    private var plexKeys: [String: PlexItemKeys] = [:]
    private var siloFacts: [String: SiloItemFacts] = [:]
    /// Watchlist guids (Plex) or Favorite ids (Silo) per server, and when they were read.
    private var lists: [String: (ids: Set<String>, readAt: Date)] = [:]

    init(servers: ServerManager, board: StatusBoard, alerts: AlertCenter, userClients: UserClients, logger: Logger) {
        self.servers = servers
        self.board = board
        self.alerts = alerts
        self.userClients = userClients
        self.logger = logger
    }

    // MARK: Server access

    func status(_ serverID: String) async throws -> ServerStatus {
        guard let status = await board.statuses[serverID] else { throw HTTPError(.notFound) }
        return status
    }

    func client(_ status: ServerStatus) async throws -> ServerClient {
        guard let connection = status.activeConnection, status.health != .offline else {
            throw HTTPError(.serviceUnavailable, message: "Stark can't reach \(status.name) right now.")
        }
        return try await servers.client(serverID: status.id, connection: connection)
    }

    func plexAccount(_ serverID: String) async throws -> (token: String, machine: String?) {
        guard let server = try await servers.server(id: serverID), server.kind == .plex else { throw HTTPError(.notFound) }
        let credential = try servers.secrets.open(json: PlexCredential.self, from: server.credentialSealed)
        return (credential.accountToken, server.remoteID)
    }

    var plexTV: PlexTVClient { PlexTVClient(transport: servers.transport, identity: servers.plexIdentity) }

    // MARK: Ids

    func keys(_ plex: PlexMediaServerClient, serverID: String, items: [String], fresh: Bool = false) async throws -> [String: PlexItemKeys] {
        let missing = fresh ? items : items.filter { plexKeys["\(serverID)|\($0)"] == nil }
        if !missing.isEmpty {
            if plexKeys.count > Self.cacheLimit { plexKeys.removeAll() }
            for found in try await plex.itemKeys(missing) { plexKeys["\(serverID)|\(found.ratingKey)"] = found }
        }
        return Dictionary(items.compactMap { id in plexKeys["\(serverID)|\(id)"].map { (id, $0) } }, uniquingKeysWith: { first, _ in first })
    }

    func facts(_ silo: SiloClient, serverID: String, items: [String]) async throws -> [String: SiloItemFacts] {
        let missing = items.filter { siloFacts["\(serverID)|\($0)"] == nil }
        if !missing.isEmpty {
            if siloFacts.count > Self.cacheLimit { siloFacts.removeAll() }
            for found in try await silo.itemFacts(missing) { siloFacts["\(serverID)|\(found.id)"] = found }
        }
        return Dictionary(items.compactMap { id in siloFacts["\(serverID)|\(id)"].map { (id, $0) } }, uniquingKeysWith: { first, _ in first })
    }

    static func listKey(_ serverID: String, _ who: Principal) -> String { "\(serverID)|\(who.personID ?? 0)" }

    /// The plex.tv token whose Watchlist the heart changes.
    func watchlistToken(_ serverID: String, _ who: Principal) async throws -> String {
        if let person = who.personID { return try await userClients.plexTVToken(personID: person) }
        return try await plexAccount(serverID).token
    }

    /// The Silo client whose Favorites the heart changes.
    func favoritesClient(_ status: ServerStatus, _ owner: SiloClient, _ who: Principal) async throws -> SiloClient {
        guard let person = who.personID else { return owner }
        guard case .silo(let silo) = try await userClients.client(personID: person, status: status) else { throw HTTPError(.notFound) }
        return silo
    }

    /// Your Watchlist guids or Favorite ids, read at most every 10 minutes.
    func list(_ status: ServerStatus, _ client: ServerClient, who: Principal, now: Date = Date()) async throws -> Set<String> {
        let key = Self.listKey(status.id, who)
        if let known = lists[key], now.timeIntervalSince(known.readAt) < Self.listLifetime { return known.ids }
        let ids: Set<String>
        switch client {
        case .plex: ids = try await plexTV.watchlistGuids(token: try await watchlistToken(status.id, who))
        case .silo(let silo): ids = try await favoritesClient(status, silo, who).favoriteIDs()
        }
        lists[key] = (ids, now)
        return ids
    }

    func note(serverID: String, who: Principal, id: String, on: Bool) {
        let key = Self.listKey(serverID, who)
        guard var known = lists[key] else { return }
        if on { known.ids.insert(id) } else { known.ids.remove(id) }
        lists[key] = known
    }

    func forget(_ serverID: String) {
        lists = lists.filter { !$0.key.hasPrefix("\(serverID)|") }
        plexKeys = plexKeys.filter { !$0.key.hasPrefix("\(serverID)|") }
        siloFacts = siloFacts.filter { !$0.key.hasPrefix("\(serverID)|") }
    }

    // MARK: Lookup

    static func plexTargets(_ keys: PlexItemKeys) -> (favorite: (ListTarget, String?)?, collect: [ListTarget]) {
        let seasonName = keys.type == "season" ? keys.title : keys.parentIndex.map { "Season \($0)" } ?? keys.parentTitle ?? "Season"
        switch keys.type {
        case "movie", "show":
            return ((ListTarget(id: keys.ratingKey, kind: keys.type, title: keys.title), keys.guid), [ListTarget(id: keys.ratingKey, kind: keys.type, title: keys.title)])
        case "season":
            let show = keys.parentRatingKey.map { (ListTarget(id: $0, kind: "show", title: keys.parentTitle ?? "Show"), keys.parentGuid) }
            let name = [keys.parentTitle, seasonName].compactMap { $0 }.joined(separator: " · ")
            return (show, [ListTarget(id: keys.ratingKey, kind: "season", title: name)])
        case "episode":
            var collect: [ListTarget] = []
            let show = keys.grandparentRatingKey.map { ListTarget(id: $0, kind: "show", title: keys.grandparentTitle ?? "Show") }
            if let show { collect.append(show) }
            if let season = keys.parentRatingKey {
                collect.append(ListTarget(id: season, kind: "season", title: [keys.grandparentTitle, seasonName].compactMap { $0 }.joined(separator: " · ")))
            }
            return (show.map { ($0, keys.grandparentGuid) }, collect)
        default:
            return (nil, [])
        }
    }

    static func siloTargets(_ facts: SiloItemFacts) -> (favorite: ListTarget?, collect: [ListTarget]) {
        switch facts.type {
        case "movie", "series":
            let target = ListTarget(id: facts.id, kind: facts.type == "series" ? "show" : "movie", title: facts.title)
            return (target, [target])
        case "episode":
            guard let series = facts.seriesID else { return (nil, []) }
            let show = ListTarget(id: series, kind: "show", title: facts.seriesTitle ?? "Show")
            return (show, [show])
        default:
            return (nil, [])
        }
    }

    func lookup(serverID: String, items: [String], who: Principal) async throws -> ListLookupResponse {
        let wanted = Array(items.filter { !$0.isEmpty && $0.count <= 200 }.prefix(400))
        let status = try await status(serverID)
        let client = try await client(status)
        switch client {
        case .plex(let plex):
            let keys = try await keys(plex, serverID: serverID, items: wanted)
            let guids = try await list(status, client, who: who)
            return ListLookupResponse(list: "watchlist", items: wanted.compactMap { id in
                guard let found = keys[id] else { return nil }
                let targets = Self.plexTargets(found)
                let favorite = targets.favorite.flatMap { target, guid in PlexWatchlist.plexID(guid: guid) == nil ? nil : (target, guid) }
                return ListLookupItem(itemID: id, favorite: favorite?.0, isFavorite: favorite?.1.map(guids.contains) ?? false, collect: targets.collect)
            })
        case .silo(let silo):
            let facts = try await facts(silo, serverID: serverID, items: wanted)
            let favorites = try await list(status, client, who: who)
            return ListLookupResponse(list: "favorites", items: wanted.compactMap { id in
                guard let found = facts[id] else { return nil }
                let targets = Self.siloTargets(found)
                return ListLookupItem(itemID: id, favorite: targets.favorite, isFavorite: targets.favorite.map { favorites.contains($0.id) } ?? false,
                                      collect: targets.collect)
            })
        }
    }

    // MARK: Heart

    func setFavorite(serverID: String, itemID: String, on: Bool, who: Principal) async throws -> FavoriteResponse {
        let status = try await status(serverID)
        let client = try await client(status)
        switch client {
        case .plex(let plex):
            guard let keys = try await keys(plex, serverID: serverID, items: [itemID])[itemID], keys.type == "movie" || keys.type == "show",
                  let guid = keys.guid, let plexID = PlexWatchlist.plexID(guid: guid) else {
                throw HTTPError(.unprocessableContent, message: "Plex's Watchlist takes movies and shows matched by Plex's own agent.")
            }
            try await plexTV.setWatchlisted(plexID: plexID, on: on, token: try await watchlistToken(serverID, who))
            note(serverID: serverID, who: who, id: guid, on: on)
            await raiseFavorite(status, itemID: itemID, title: keys.title, list: "Watchlist", on: on, by: who)
        case .silo(let silo):
            try await favoritesClient(status, silo, who).setFavorite(contentID: itemID, on: on)
            note(serverID: serverID, who: who, id: itemID, on: on)
            let title = try? await facts(silo, serverID: serverID, items: [itemID])[itemID]?.title
            await raiseFavorite(status, itemID: itemID, title: title, list: "Favorites", on: on, by: who)
        }
        return FavoriteResponse(itemID: itemID, isFavorite: on)
    }

    // MARK: Collections

    func collections(serverID: String, itemID: String) async throws -> CollectionsResponse {
        let status = try await status(serverID)
        let poster: (String) -> String? = { ServerManager.posterPath(serverID: serverID, imagePath: $0) }
        switch try await client(status) {
        case .plex(let plex):
            // Read afresh: which collections it's in is what this view is for.
            guard let keys = try await keys(plex, serverID: serverID, items: [itemID], fresh: true)[itemID], let section = keys.librarySection,
                  ["movie", "show", "season"].contains(keys.type) else {
                throw HTTPError(.unprocessableContent, message: "Only movies, shows and seasons go into collections.")
            }
            let inside = Set(keys.collections.map { $0.lowercased() })
            let choices = try await plex.collections(section: section)
                .filter { !$0.smart && ($0.subtype == nil || $0.subtype == keys.type || ($0.count ?? 0) == 0) }
                .map { CollectionChoice(id: $0.ratingKey, title: $0.title, poster: $0.thumb.flatMap(poster), count: $0.count, member: inside.contains($0.title.lowercased())) }
            return CollectionsResponse(itemID: itemID, kind: keys.type, title: Self.plexTitle(keys), collections: Self.sorted(choices))
        case .silo(let silo):
            guard let facts = try await facts(silo, serverID: serverID, items: [itemID])[itemID], facts.type == "movie" || facts.type == "series",
                  let library = facts.libraryIDs.first else {
                throw HTTPError(.unprocessableContent, message: "Silo keeps movies and shows in collections, not seasons or episodes.")
            }
            async let listed = silo.collections(library: library)
            async let inside = silo.collectionIDs(containing: itemID)
            let member = try await inside
            let choices = try await listed.filter(\.manual).map {
                CollectionChoice(id: $0.id, title: $0.title, poster: $0.posterURL.flatMap { SiloClient.posterPath($0, posterPath: poster) }, count: $0.count,
                                 member: member.contains($0.id))
            }
            return CollectionsResponse(itemID: itemID, kind: facts.type == "series" ? "show" : "movie", title: facts.title, collections: Self.sorted(choices))
        }
    }

    static func sorted(_ choices: [CollectionChoice]) -> [CollectionChoice] {
        choices.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    static func plexTitle(_ keys: PlexItemKeys) -> String {
        keys.type == "season" ? [keys.parentTitle, keys.title].compactMap { $0 }.joined(separator: " · ") : keys.title
    }

    func setInCollection(serverID: String, itemID: String, collection: String, on: Bool, by who: Principal = .owner("")) async throws -> CollectionsResponse {
        let status = try await status(serverID)
        switch try await client(status) {
        case .plex(let plex):
            if on {
                guard let machine = try await plexAccount(serverID).machine else { throw HTTPError(.conflict, message: "Stark doesn't know this Plex server's id yet.") }
                try await plex.addToCollection(collection, ratingKey: itemID, machineIdentifier: machine)
            } else {
                try await plex.removeFromCollection(collection, ratingKey: itemID)
            }
        case .silo(let silo):
            try await silo.setInCollection(collection, contentID: itemID, on: on)
        }
        let result = try await collections(serverID: serverID, itemID: itemID)
        let name = result.collections.first { $0.id == collection }?.title
        await raiseCollection(status, itemID: itemID, title: result.title, collection: name, on: on, isNew: false, by: who)
        return result
    }

    func createCollection(serverID: String, itemID: String, title: String, by who: Principal = .owner("")) async throws -> CollectionsResponse {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...200).contains(name.count) else { throw HTTPError(.badRequest, message: "Give the collection a name of up to 200 characters.") }
        let status = try await status(serverID)
        switch try await client(status) {
        case .plex(let plex):
            guard let keys = try await keys(plex, serverID: serverID, items: [itemID])[itemID], let section = keys.librarySection,
                  let type = PlexMediaServerClient.typeNumber(keys.type), type != 4 else { throw HTTPError(.unprocessableContent) }
            guard let machine = try await plexAccount(serverID).machine else { throw HTTPError(.conflict, message: "Stark doesn't know this Plex server's id yet.") }
            try await plex.createCollection(title: name, section: section, type: type, ratingKey: itemID, machineIdentifier: machine)
        case .silo(let silo):
            guard let facts = try await facts(silo, serverID: serverID, items: [itemID])[itemID], let library = facts.libraryIDs.first else {
                throw HTTPError(.unprocessableContent)
            }
            let id = try await silo.createCollection(title: name, library: library)
            try await silo.setInCollection(id, contentID: itemID, on: true)
        }
        let result = try await collections(serverID: serverID, itemID: itemID)
        await raiseCollection(status, itemID: itemID, title: result.title, collection: name, on: true, isNew: true, by: who)
        return result
    }

    // MARK: Alerts

    /// "Hearted in Stark" or "Heart removed in Stark".
    func raiseFavorite(_ status: ServerStatus, itemID: String, title: String?, list: String, on: Bool, by who: Principal = .owner("")) async {
        let shown = Self.shownTitle(title)
        var alert = StarkAlert(
            kind: on ? .favoriteAdded : .favoriteRemoved, serverID: status.id, serverName: status.name,
            title: Self.byline(who, on ? "added \(shown) to \(list)" : "removed \(shown) from \(list)"),
            body: status.kind == .plex ? "Your Plex Watchlist, from \(status.name)." : "Your Favorites on \(status.name).", severity: .info
        )
        alert.media = shown
        alert.account = who.name.isEmpty ? nil : who.name
        alert.personID = who.personID
        await raise(alert, status: status, itemID: itemID)
    }

    /// "Gavin added Heat to Watchlist", or "Added Heat to Watchlist" when nobody is named.
    static func byline(_ who: Principal, _ action: String) -> String {
        guard !who.name.isEmpty else { return action.prefix(1).uppercased() + action.dropFirst() }
        return "\(who.name) \(action)"
    }

    /// "Added to a collection" or "Removed from a collection".
    func raiseCollection(_ status: ServerStatus, itemID: String, title: String, collection: String?, on: Bool, isNew: Bool, by who: Principal = .owner("")) async {
        let shown = Self.shownTitle(title)
        let target = collection.map { "\(isNew ? "the new collection " : "")\($0)" } ?? "a collection"
        var alert = StarkAlert(
            kind: on ? .collectionAdded : .collectionRemoved, serverID: status.id, serverName: status.name,
            title: Self.byline(who, on ? "added \(shown) to \(target)" : "removed \(shown) from \(target)"),
            body: "Collections on \(status.name).", severity: .info
        )
        alert.media = shown
        alert.account = who.name.isEmpty ? nil : who.name
        alert.personID = who.personID
        await raise(alert, status: status, itemID: itemID)
    }

    static func shownTitle(_ title: String?) -> String {
        let trimmed = (title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "a title" : String(trimmed.prefix(300))
    }

    /// Raises the alert, reading the title's poster only when it goes to Apprise, so an alert
    /// that's off costs the server nothing.
    private func raise(_ alert: StarkAlert, status: ServerStatus, itemID: String) async {
        let route = await alerts.route(for: alert.kind)
        guard route.apprise || route.events else { return }
        var alert = alert
        if route.apprise, let connection = status.activeConnection,
           let details = try? await servers.mediaDetails(serverID: status.id, itemID: itemID, connection: connection),
           let poster = details.posterPath {
            alert.posterImage = RatingsCenter.plexImage(poster)
        }
        await alerts.raise(alert)
    }
}

func addListRoutes(_ group: RouterGroup<StarkRequestContext>, _ services: StarkServices) {
    let center = services.lists

    @Sendable func ids(_ context: StarkRequestContext) throws -> (String, String) {
        let id = try context.parameters.require("id")
        let item = try context.parameters.require("itemId")
        guard (1...200).contains(item.count) else { throw HTTPError(.badRequest) }
        return (id, item)
    }

    @Sendable func run<T>(_ what: String, _ body: () async throws -> T) async throws -> T {
        do {
            return try await body()
        } catch {
            services.logger.info("\(what) failed: \(error)")
            throw ServerManagement.readable(error)
        }
    }

    /// Hearts and collection targets for many titles at once.
    group.post("servers/{id}/lists/lookup") { request, context -> ListLookupResponse in
        let id = try context.parameters.require("id")
        let body = try await request.decode(as: ListLookupRequest.self, context: context)
        return try await run("List lookup on \(id)") { try await center.lookup(serverID: id, items: body.items, who: context.principal ?? .owner("")) }
    }

    /// Puts a movie or show on your Watchlist (Plex) or Favorites (Silo), or takes it off.
    group.put("servers/{id}/items/{itemId}/favorite") { request, context -> FavoriteResponse in
        let (id, item) = try ids(context)
        let body = try await request.decode(as: FavoriteRequest.self, context: context)
        let result = try await run("Favorite \(item) on \(id)") { try await center.setFavorite(serverID: id, itemID: item, on: body.on, who: context.principal ?? .owner("")) }
        await services.audit.record(body.on ? "favorite.add" : "favorite.remove", detail: "\(id) \(item)", ip: context.clientIP)
        return result
    }

    /// The regular collections in the title's library, and which hold it.
    group.get("servers/{id}/items/{itemId}/collections") { _, context -> CollectionsResponse in
        let (id, item) = try ids(context)
        return try await run("Collections for \(item) on \(id)") { try await center.collections(serverID: id, itemID: item) }
    }

    /// Makes a new collection holding the title.
    group.post("servers/{id}/items/{itemId}/collections") { request, context -> CollectionsResponse in
        let (id, item) = try ids(context)
        let body = try await request.decode(as: NewCollectionRequest.self, context: context)
        let result = try await run("New collection for \(item) on \(id)") { try await center.createCollection(serverID: id, itemID: item, title: body.title, by: context.principal ?? .owner("")) }
        await services.audit.record("collection.create", detail: "\(id) \(item) \(body.title.prefix(100))", ip: context.clientIP)
        return result
    }

    group.put("servers/{id}/items/{itemId}/collections/{collectionId}") { _, context -> CollectionsResponse in
        let (id, item) = try ids(context)
        let collection = try context.parameters.require("collectionId")
        guard (1...200).contains(collection.count) else { throw HTTPError(.badRequest) }
        let result = try await run("Add \(item) to collection on \(id)") { try await center.setInCollection(serverID: id, itemID: item, collection: collection, on: true, by: context.principal ?? .owner("")) }
        await services.audit.record("collection.add", detail: "\(id) \(item) → \(collection)", ip: context.clientIP)
        return result
    }

    group.delete("servers/{id}/items/{itemId}/collections/{collectionId}") { _, context -> CollectionsResponse in
        let (id, item) = try ids(context)
        let collection = try context.parameters.require("collectionId")
        guard (1...200).contains(collection.count) else { throw HTTPError(.badRequest) }
        let result = try await run("Remove \(item) from collection on \(id)") { try await center.setInCollection(serverID: id, itemID: item, collection: collection, on: false, by: context.principal ?? .owner("")) }
        await services.audit.record("collection.remove", detail: "\(id) \(item) ← \(collection)", ip: context.clientIP)
        return result
    }
}
