import Foundation
import Hummingbird
import Logging
import PlexKit
import ServiceLifecycle
import SiloKit
import StarkCore

// Features: Libraries, Recently Added, Top Played and Graphs. Each reads the server itself.
// Recently Added reads only while it is open. Top Played and Graphs read the server's own
// history and keep it for 10 minutes. Library counts and sizes are worked out once a day.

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

struct TopPlayedItem: Codable, Sendable, Equatable {
    var key: String
    var title: String
    /// The movie, or the show's most recently played episode, for Media details.
    var itemID: String
    var poster: String?
    var plays: Int
    var users: Int
}

struct TopPlayedResponse: ResponseCodable {
    var items: [TopPlayedItem]
    var readAt: Date
}

/// Plays and time watched, movies and TV apart, for one bar.
struct GraphBucket: Codable, Sendable, Equatable {
    var label: String
    var movies: Int = 0
    var tv: Int = 0
    var movieSeconds: Double = 0
    var tvSeconds: Double = 0
}

struct GraphsResponse: ResponseCodable {
    var days: [GraphBucket]
    var months: [GraphBucket]
    var weekdays: [GraphBucket]
    var users: [GraphBucket]
    /// Plex's history has no time watched, so durations are the length of what was watched.
    var durationsEstimated: Bool
    var readAt: Date
}

enum FeaturePeriod: String, Sendable {
    case week = "7d", month = "30d", quarter = "90d", year, all

    var days: Int? {
        switch self {
        case .week: 7
        case .month: 30
        case .quarter: 90
        case .year: 365
        case .all: nil
        }
    }
}

actor FeatureService {
    static let historyKeep: TimeInterval = 600
    static let countHour = 4

    let database: Database
    let servers: ServerManager
    let board: StatusBoard
    let logger: Logger
    private var history: [String: (since: Date?, at: Date, plays: [HistoryPlay])] = [:]
    private var historyTasks: [String: Task<[HistoryPlay], Error>] = [:]
    private var plexLengths: [String: [String: Double]] = [:]
    private var owners: [String: String] = [:]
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

    // MARK: History

    /// The server's plays since `since`, kept for 10 minutes so Top Played and Graphs can share them.
    func plays(serverID: String, since: Date?, now: Date = Date()) async throws -> (plays: [HistoryPlay], readAt: Date) {
        if let cached = history[serverID], now.timeIntervalSince(cached.at) < Self.historyKeep,
           cached.since == nil || (since.map { $0 >= cached.since! } ?? false) {
            return (cached.plays.filter { since == nil || $0.at >= since! }, cached.at)
        }
        let (_, client) = try await client(serverID)
        var plays: [HistoryPlay]
        switch client {
        case .plex(let plex):
            let names = (try? await plex.accounts()) ?? [:]
            plays = try await plex.historyPlays(since: since, names: names)
            owners[serverID] = "1"
        case .silo(let silo):
            plays = try await silo.historyPlays(since: since)
            if owners[serverID] == nil, let owner = try? await silo.users().first(where: { $0.is_owner == true }) { owners[serverID] = owner.id }
        }
        if let since { plays = plays.filter { $0.at >= since } }
        history[serverID] = (since, now, plays)
        return (plays, now)
    }

    /// Plex's history has no time watched; fill in each item's length, which Stark remembers.
    func withLengths(_ plays: [HistoryPlay], serverID: String) async throws -> [HistoryPlay] {
        guard plays.contains(where: { $0.seconds == nil }) else { return plays }
        let (_, client) = try await client(serverID)
        guard case .plex(let plex) = client else { return plays }
        var known = plexLengths[serverID] ?? [:]
        let missing = Set(plays.filter { $0.seconds == nil }.map(\.itemID)).subtracting(known.keys)
        if !missing.isEmpty {
            let found = try await plex.durations(ratingKeys: Array(missing).sorted())
            known.merge(found) { _, new in new }
            for key in missing where found[key] == nil { known[key] = 0 }
            plexLengths[serverID] = known
        }
        return plays.map { play in
            var play = play
            if play.seconds == nil { play.seconds = known[play.itemID] }
            return play
        }
    }

    /// Person names Stark knows for a server's accounts, so a person reads the same everywhere.
    func names(serverID: String) async -> [String: String] {
        let rows = (try? await database.query(
            "SELECT a.external_id, COALESCE(NULLIF(p.alias, ''), p.name) AS name FROM watch_accounts a JOIN watch_people p ON p.id = a.person_id WHERE a.server_id = ?", [.text(serverID)]
        )) ?? []
        var names: [String: String] = [:]
        for row in rows {
            if let id = row.column("external_id")?.string, let name = row.column("name")?.string { names[id] = name }
        }
        return names
    }

    // MARK: Top Played

    func topPlayed(serverID: String, shows: Bool, users: String, period: FeaturePeriod, now: Date = Date()) async throws -> TopPlayedResponse {
        let since = period.days.map { now.addingTimeInterval(-Double($0) * 86400) }
        let (plays, readAt) = try await plays(serverID: serverID, since: since, now: now)
        let kind = await board.statuses[serverID]?.kind
        let owner = owners[serverID]
        let chosen = plays.filter { play in
            guard play.isMovie != shows else { return false }
            switch users {
            case "me": return owner != nil && play.userID == owner
            case "others": return owner == nil || play.userID != owner
            default: return true
            }
        }
        return TopPlayedResponse(items: Self.top(chosen, serverID: serverID, kind: kind, limit: 25), readAt: readAt)
    }

    static func top(_ plays: [HistoryPlay], serverID: String, kind: ServerKind?, limit: Int) -> [TopPlayedItem] {
        var groups: [String: (first: HistoryPlay, plays: Int, users: Set<String>)] = [:]
        // Newest first, so each group keeps its most recent play.
        for play in plays.sorted(by: { $0.at > $1.at }) {
            if var group = groups[play.groupKey] {
                group.plays += 1
                group.users.insert(play.userID)
                groups[play.groupKey] = group
            } else {
                groups[play.groupKey] = (play, 1, [play.userID])
            }
        }
        return groups.values
            .sorted { ($0.plays, $0.users.count, $1.first.title) > ($1.plays, $1.users.count, $0.first.title) }
            .prefix(limit)
            .map { group in
                let poster = kind == .plex
                    ? group.first.posterImage.flatMap { ServerManager.posterPath(serverID: serverID, imagePath: $0) }
                    : WatchStats.poster(serverID: serverID, kind: kind?.rawValue, image: nil, item: group.first.itemID)
                return TopPlayedItem(key: group.first.groupKey, title: group.first.title, itemID: group.first.itemID, poster: poster,
                                     plays: group.plays, users: group.users.count)
            }
    }

    // MARK: Graphs

    func graphs(serverID: String, period: FeaturePeriod, offsetSeconds: Int, now: Date = Date()) async throws -> GraphsResponse {
        let days = period.days ?? 365
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: offsetSeconds) ?? .gmt
        let firstDay = calendar.date(byAdding: .day, value: -(days - 1), to: calendar.startOfDay(for: now))!
        let (raw, readAt) = try await plays(serverID: serverID, since: firstDay, now: now)
        let plays = try await withLengths(raw, serverID: serverID)
        let names = await names(serverID: serverID)
        var result = Self.graphs(plays, firstDay: firstDay, days: days, calendar: calendar, names: names)
        result.durationsEstimated = await board.statuses[serverID]?.kind == .plex
        result.readAt = readAt
        return result
    }

    static func graphs(_ plays: [HistoryPlay], firstDay: Date, days: Int, calendar: Calendar, names: [String: String]) -> GraphsResponse {
        func key(_ date: Date, _ format: String) -> String {
            let parts = calendar.dateComponents([.year, .month, .day], from: date)
            return format == "day"
                ? String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
                : String(format: "%04d-%02d", parts.year!, parts.month!)
        }
        var dayBuckets: [GraphBucket] = []
        var monthBuckets: [GraphBucket] = []
        for offset in 0..<days {
            let date = calendar.date(byAdding: .day, value: offset, to: firstDay)!
            dayBuckets.append(GraphBucket(label: key(date, "day")))
            if monthBuckets.last?.label != key(date, "month") { monthBuckets.append(GraphBucket(label: key(date, "month"))) }
        }
        let dayIndex = Dictionary(uniqueKeysWithValues: dayBuckets.enumerated().map { ($1.label, $0) })
        let monthIndex = Dictionary(uniqueKeysWithValues: monthBuckets.enumerated().map { ($1.label, $0) })
        var weekdays = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"].map { GraphBucket(label: $0) }
        var users: [String: GraphBucket] = [:]

        func add(_ play: HistoryPlay, to bucket: inout GraphBucket) {
            if play.isMovie {
                bucket.movies += 1
                bucket.movieSeconds += play.seconds ?? 0
            } else {
                bucket.tv += 1
                bucket.tvSeconds += play.seconds ?? 0
            }
        }
        for play in plays where play.at >= firstDay {
            if let index = dayIndex[key(play.at, "day")] { add(play, to: &dayBuckets[index]) }
            if let index = monthIndex[key(play.at, "month")] { add(play, to: &monthBuckets[index]) }
            // Calendar weekdays run Sunday (1) to Saturday (7); the chart starts on Monday.
            let weekday = (calendar.component(.weekday, from: play.at) + 5) % 7
            add(play, to: &weekdays[weekday])
            let name = names[play.userID] ?? play.userName ?? "Unknown user"
            add(play, to: &users[name, default: GraphBucket(label: name)])
        }
        let topUsers = users.values.sorted { ($0.movies + $0.tv, $1.label) > ($1.movies + $1.tv, $0.label) }.prefix(10)
        return GraphsResponse(days: dayBuckets, months: monthBuckets, weekdays: weekdays, users: Array(topUsers), durationsEstimated: false, readAt: Date())
    }

    func forget(_ serverID: String) {
        history[serverID] = nil
        plexLengths[serverID] = nil
        owners[serverID] = nil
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

    group.get("features/{server}/top") { request, context -> TopPlayedResponse in
        let query = request.uri.queryParameters
        return try await services.features.topPlayed(
            serverID: server(context), shows: query.get("type") == "show", users: query.get("users") ?? "everyone",
            period: query.get("period").flatMap(FeaturePeriod.init(rawValue:)) ?? .month
        )
    }

    group.get("features/{server}/graphs") { request, context -> GraphsResponse in
        let query = request.uri.queryParameters
        let period = query.get("period").flatMap(FeaturePeriod.init(rawValue:)).flatMap { $0 == .all || $0 == .week ? nil : $0 } ?? .month
        let offset = max(-14 * 3600, min(14 * 3600, (query.get("tz").flatMap { Int($0) } ?? 0) * 60))
        return try await services.features.graphs(serverID: server(context), period: period, offsetSeconds: offset)
    }
}
