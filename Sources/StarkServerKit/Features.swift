import Foundation
import Hummingbird
import Logging
import PlexKit
import ServiceLifecycle
import SiloKit
import StarkCore

// Insights > Library: Libraries and Recently Added. Each reads the server itself. Recently Added
// reads only while it is open. Library counts and sizes are worked out once a day. Watch
// statistics read no server: they come from Stark's own history (WatchStats).

/// The owner's library order and hidden libraries, per server, kept in Stark.
struct LibraryLayout: Codable, Sendable, Equatable, ResponseCodable {
    var order: [String] = []
    var hidden: [String] = []
}

struct StoredLibraryFacts: Codable, Sendable {
    var countedAt: Date
    var libraries: [String: LibraryFacts]
}

struct LibraryCard: Codable, Sendable, Equatable {
    var id: String
    var name: String
    var kind: String
    var hidden: Bool
    var movies: Int?
    var shows: Int?
    var episodes: Int?
    var sizeBytes: Int64?
    /// Plex: when the library was created. Silo: when its oldest item was added.
    var since: Date?
    var backdrop: String?
}

struct LibrariesResponse: ResponseCodable {
    var libraries: [LibraryCard]
    var countedAt: Date?
    var counting: Bool
    var problem: String?
}

struct RecentlyAddedResponse: ResponseCodable {
    var items: [AddedItem]
}

actor FeatureService {
    static let countHour = 4

    let database: Database
    let servers: ServerManager
    let board: StatusBoard
    let logger: Logger
    private var counting: Set<String> = []

    init(database: Database, servers: ServerManager, board: StatusBoard, logger: Logger) {
        self.database = database
        self.servers = servers
        self.board = board
        self.logger = logger
    }

    func client(_ serverID: String) async throws -> (ServerStatus, ServerClient) {
        guard let status = await board.statuses[serverID] else { throw UserFacingError(status: 404, message: "That server isn't in Stark.") }
        guard let connection = status.activeConnection else { throw UserFacingError(status: 409, message: "\(status.name) is offline.") }
        return (status, try await servers.client(serverID: serverID, connection: connection))
    }

    // MARK: Libraries

    func libraries(serverID: String) async throws -> LibrariesResponse {
        let (_, client) = try await client(serverID)
        let list: [LibraryInfo]
        switch client {
        case .plex(let plex): list = try await plex.libraries()
        case .silo(let silo): list = try await silo.libraries()
        }
        let layout = await self.layout(serverID: serverID)
        let stored = try? await database.jsonSetting(Self.factsKey(serverID), as: StoredLibraryFacts.self)
        if stored == nil, !counting.contains(serverID) { startCount(serverID: serverID) }
        let cards = Self.cards(list, layout: layout, facts: stored?.libraries ?? [:], serverID: serverID, plex: { if case .plex = client { true } else { false } }())
        return LibrariesResponse(libraries: cards, countedAt: stored?.countedAt, counting: counting.contains(serverID))
    }

    static func cards(_ list: [LibraryInfo], layout: LibraryLayout, facts: [String: LibraryFacts], serverID: String, plex: Bool) -> [LibraryCard] {
        let position = Dictionary(layout.order.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        let ordered = list.enumerated().sorted { a, b in
            (position[a.element.id] ?? Int.max, a.offset) < (position[b.element.id] ?? Int.max, b.offset)
        }.map(\.element)
        return ordered.map { library in
            let fact = facts[library.id]
            var backdrop: String?
            if let image = fact?.backdropImage { backdrop = ServerManager.posterPath(serverID: serverID, imagePath: image) }
            if let item = fact?.backdropItem { backdrop = WatchStats.poster(serverID: serverID, kind: ServerKind.silo.rawValue, image: nil, item: item) }
            return LibraryCard(
                id: library.id, name: library.name, kind: library.kind, hidden: layout.hidden.contains(library.id),
                movies: fact?.movies, shows: fact?.shows, episodes: fact?.episodes, sizeBytes: fact?.sizeBytes,
                since: plex ? library.createdAt : fact?.oldestAddedAt, backdrop: backdrop
            )
        }
    }

    func layout(serverID: String) async -> LibraryLayout {
        (try? await database.jsonSetting(Self.layoutKey(serverID), as: LibraryLayout.self)) ?? LibraryLayout()
    }

    func saveLayout(_ layout: LibraryLayout, serverID: String) async throws {
        let clean = LibraryLayout(order: Array(layout.order.prefix(200)).map { String($0.prefix(200)) }, hidden: Array(layout.hidden.prefix(200)).map { String($0.prefix(200)) })
        try await database.storeJSONSetting(Self.layoutKey(serverID), clean)
    }

    static func layoutKey(_ serverID: String) -> String { "features.libraries.layout.\(serverID)" }
    static func factsKey(_ serverID: String) -> String { "features.libraries.facts.\(serverID)" }

    /// Counts every library on a server in the background.
    func startCount(serverID: String) {
        guard !counting.contains(serverID) else { return }
        counting.insert(serverID)
        Task { await self.count(serverID: serverID) }
    }

    private func count(serverID: String) async {
        defer { counting.remove(serverID) }
        do {
            let (status, client) = try await client(serverID)
            var facts: [String: LibraryFacts] = [:]
            switch client {
            case .plex(let plex):
                for library in try await plex.libraries() { facts[library.id] = try await plex.libraryFacts(library) }
            case .silo(let silo):
                for library in try await silo.libraries() { facts[library.id] = try await silo.libraryFacts(library) }
            }
            try await database.storeJSONSetting(Self.factsKey(serverID), StoredLibraryFacts(countedAt: Date(), libraries: facts))
            logger.info("Counted \(facts.count) libraries on \(status.name)")
        } catch {
            logger.info("Libraries on \(serverID) not counted: \(error)")
        }
    }

    /// Recounts, once a day from 4 AM, the libraries of servers someone has looked at.
    func dailyCount(now: Date = Date(), calendar: Calendar = .current) async {
        guard let boundary = Self.lastCountTime(now: now, calendar: calendar) else { return }
        for status in await board.snapshot where status.kind == .plex || status.kind == .silo {
            guard status.activeConnection != nil, !counting.contains(status.id),
                  let stored = try? await database.jsonSetting(Self.factsKey(status.id), as: StoredLibraryFacts.self),
                  stored.countedAt < boundary else { continue }
            counting.insert(status.id)
            await count(serverID: status.id)
        }
    }

    /// The most recent 4 AM at or before `now`.
    static func lastCountTime(now: Date, calendar: Calendar) -> Date? {
        guard let today = calendar.date(bySettingHour: countHour, minute: 0, second: 0, of: now) else { return nil }
        return today <= now ? today : calendar.date(byAdding: .day, value: -1, to: today)
    }

    // MARK: Recently Added

    func recentlyAdded(serverID: String, type: String) async throws -> [AddedItem] {
        let (_, client) = try await client(serverID)
        let poster: (String) -> String? = { ServerManager.posterPath(serverID: serverID, imagePath: $0) }
        let movies = type != "show", episodes = type != "movie"
        switch client {
        case .plex(let plex): return try await plex.recentlyAdded(movies: movies, episodes: episodes, limit: 40, posterPath: poster)
        case .silo(let silo): return try await silo.recentlyAdded(movies: movies, episodes: episodes, limit: 40, posterPath: poster)
        }
    }

    func forget(_ serverID: String) {
        counting.remove(serverID)
    }
}

extension Database {
    func jsonSetting<T: Decodable>(_ key: String, as type: T.Type) async throws -> T? {
        guard let raw = try await query("SELECT value FROM settings WHERE key = ?", [.text(key)]).first?.column("value")?.string else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(T.self, from: Data(raw.utf8))
    }

    func storeJSONSetting<T: Encodable>(_ key: String, _ value: T) async throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let json = String(decoding: try encoder.encode(value), as: UTF8.self)
        try await query(
            "INSERT INTO settings (key, value) VALUES (?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value", [.text(key), .text(json)]
        )
    }
}

/// Recounts libraries once a day from 4 AM, Stark's local time.
struct LibraryCountService: Service {
    let features: FeatureService

    func run() async throws {
        try? await Task.sleep(for: .seconds(120))
        while !Task.isShuttingDownGracefully, !Task.isCancelled {
            await features.dailyCount()
            try await Task.sleep(for: .seconds(900))
        }
    }
}

func addFeatureRoutes(_ group: RouterGroup<StarkRequestContext>, _ services: StarkServices) {
    @Sendable func server(_ context: StarkRequestContext) throws -> String {
        let id = try context.parameters.require("server")
        guard id.count <= 100 else { throw HTTPError(.badRequest) }
        return id
    }

    group.get("features/{server}/libraries") { _, context -> LibrariesResponse in
        try await services.features.libraries(serverID: server(context))
    }

    group.put("features/{server}/libraries/layout") { request, context -> LibraryLayout in
        let id = try server(context)
        let layout = try await request.decode(as: LibraryLayout.self, context: context)
        try await services.features.saveLayout(layout, serverID: id)
        return await services.features.layout(serverID: id)
    }

    group.post("features/{server}/libraries/count") { _, context -> Response in
        await services.features.startCount(serverID: try server(context))
        return Response(status: .accepted)
    }

    group.get("features/{server}/recent") { request, context -> RecentlyAddedResponse in
        let type = request.uri.queryParameters.get("type") ?? "all"
        return RecentlyAddedResponse(items: try await services.features.recentlyAdded(serverID: server(context), type: type))
    }
}
