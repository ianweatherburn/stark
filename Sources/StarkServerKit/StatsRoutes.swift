import Foundation
import Hummingbird
import HTTPTypes
import NIOCore
import SiloKit
import StarkCore

struct LinkAccountRequest: Decodable {
    /// The person to join, or nil to make the account a person of its own.
    var personId: Int?
}

struct EventsKeyRequest: Decodable {
    /// Empty or nil removes the key.
    var apiKey: String?
}

struct LiveConnectionResponse: ResponseCodable {
    var live: Bool
    var refused: Bool
    var eventsKeySet: Bool
}

struct PersonLookupResponse: ResponseCodable {
    var personID: Int?
}

struct RenamePersonRequest: Decodable {
    var name: String?
    /// Sets the alias; an empty alias clears it.
    var alias: String?
    /// Hides the person from the Users page, or shows them again.
    var hidden: Bool?
}

/// Silo's poster links expire, so Stark keeps a fresh one per title for a while.
actor PosterLinks {
    private var links: [String: (path: String, at: Date)] = [:]
    static let keep: TimeInterval = 30 * 60

    func path(_ key: String, now: Date = Date()) -> String? {
        guard let entry = links[key], now.timeIntervalSince(entry.at) < Self.keep else { return nil }
        return entry.path
    }

    func store(_ key: String, _ path: String, now: Date = Date()) {
        if links.count > 2000 { links = links.filter { now.timeIntervalSince($0.value.at) < Self.keep } }
        links[key] = (path, now)
    }
}

/// Watch statistics. Everything comes from Stark's own history; only Silo posters ask Silo.
func addStatsRoutes(_ group: RouterGroup<StarkRequestContext>, _ services: StarkServices) {
    let posterLinks = PosterLinks()

    /// A non-admin's statistics: their own plays, or everyone's on their servers when an admin
    /// opened Everyone's statistics.
    @Sendable func filter(_ request: Request, _ context: StarkRequestContext) async -> StatsFilter {
        let query = request.uri.queryParameters
        var filter = StatsFilter(
            period: query.get("period"), server: query.get("server"),
            offsetMinutes: query.get("tz").flatMap { Int($0) }, who: query.get("who"), media: query.get("media")
        )
        await services.statsLimit(context)?.apply(&filter)
        return filter
    }

    /// Whether Stark has a live connection to a server, and for Silo whether a live events key is set.
    group.get("servers/{id}/live") { _, context -> LiveConnectionResponse in
        let id = try context.parameters.require("id")
        return LiveConnectionResponse(
            live: await services.activity.live.contains(id), refused: await services.realtime.isRefused(id),
            eventsKeySet: (try? await services.servers.hasSiloEventsKey(serverID: id)) ?? false
        )
    }

    group.put("servers/{id}/silo/events-key") { request, context -> Response in
        let id = try context.parameters.require("id")
        let body = try await request.decode(as: EventsKeyRequest.self, context: context)
        let key = body.apiKey?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (key?.count ?? 0) <= 500 else { throw HTTPError(.badRequest) }
        do {
            try await services.servers.setSiloEventsKey(
                serverID: id, key: key?.isEmpty == false ? key : nil, connection: await services.board.statuses[id]?.activeConnection
            )
        } catch ServerClientError.notFound {
            throw HTTPError(.notFound)
        }
        await services.realtime.retry(id)
        await services.audit.record(key?.isEmpty == false ? "silo.events_key.set" : "silo.events_key.removed", detail: id, ip: context.clientIP)
        return Response(status: .noContent)
    }

    group.get("stats/overview") { request, context -> StatsOverview in
        let own = await filter(request, context)
        var overview = try await services.watchStats.overview(own)
        // Playback (how streams play) counts everyone's streams on the servers this person
        // reaches; it names no one. Without Everyone's statistics, the rest stays their own.
        if let scope = await services.statsLimit(context), !scope.everyone {
            var wide = own
            wide.scope = .none
            wide.who = .everyone
            wide.reach = scope.reach
            let all = try await services.watchStats.overview(wide)
            overview.concurrency = all.concurrency
            overview.quality = all.quality
            overview.reasons = all.reasons
            overview.devices = all.devices
            overview.resolutions = all.resolutions
            overview.platforms = all.platforms
            overview.peakBandwidth = all.peakBandwidth
        }
        return overview
    }

    /// One title's statistics: ?type=movie|show&title=…&year=…
    group.get("stats/title") { request, context -> StatsTitleDetail in
        let query = request.uri.queryParameters
        guard let title = query.get("title"), (1...300).contains(title.count) else { throw HTTPError(.badRequest) }
        var scoped = await filter(request, context)
        switch query.get("type") {
        case "movie": scoped.scope = .movie(title: title, year: query.get("year").flatMap { Int($0) })
        case "show": scoped.scope = .show(title)
        default: throw HTTPError(.badRequest)
        }
        return try await services.watchStats.title(scoped)
    }

    /// Which Stark user a server's user is: ?server=…&user=…&name=…
    group.get("stats/person-lookup") { request, _ -> PersonLookupResponse in
        let query = request.uri.queryParameters
        guard let server = query.get("server"), server.count <= 100 else { throw HTTPError(.badRequest) }
        let user = query.get("user").map { String($0.prefix(200)) }
        let name = query.get("name").map { String($0.prefix(200)) }
        return PersonLookupResponse(personID: try await services.watchStats.personID(serverID: server, userID: user, name: name))
    }

    group.get("stats/people/{id}") { request, context -> StatsPersonDetail in
        guard let id = context.parameters.get("id").flatMap({ Int($0) }) else { throw HTTPError(.badRequest) }
        let limit = await services.statsLimit(context)
        if let limit, !limit.everyone, limit.own != id { throw HTTPError(.notFound) }
        var scoped = await filter(request, context)
        scoped.scope = .person(id)
        scoped.excludePerson = nil
        return try await services.watchStats.person(scoped)
    }

    group.get("stats/people") { request, context -> StatsPeople in
        var everyone = await filter(request, context)
        everyone.scope = .none
        everyone.excludePerson = nil
        var people = try await services.watchStats.people(everyone)
        if let limit = await services.statsLimit(context), !limit.everyone { people.people = people.people.filter { $0.id == limit.own } }
        return people
    }

    group.get("stats/libraries") { request, context -> StatsLibraries in
        try await services.watchStats.libraries(await filter(request, context))
    }

    /// Links an account to a person, or splits it off on its own.
    group.post("stats/accounts/{id}/link") { request, context -> Response in
        guard let id = context.parameters.get("id").flatMap({ Int($0) }) else { throw HTTPError(.badRequest) }
        let body = try await request.decode(as: LinkAccountRequest.self, context: context)
        do {
            try await services.watchHistory.link(accountID: id, personID: body.personId)
        } catch WatchHistoryError.notFound {
            throw HTTPError(.notFound, message: "That account or person isn't in Stark's history.")
        }
        await services.audit.record("stats.account_linked", detail: "\(id) → \(body.personId.map(String.init) ?? "own")", ip: context.clientIP)
        return Response(status: .noContent)
    }

    group.put("stats/people/{id}") { request, context -> Response in
        guard let id = context.parameters.get("id").flatMap({ Int($0) }) else { throw HTTPError(.badRequest) }
        let body = try await request.decode(as: RenamePersonRequest.self, context: context)
        do {
            if let alias = body.alias {
                let trimmed = alias.trimmingCharacters(in: .whitespacesAndNewlines)
                guard trimmed.count <= 60, !trimmed.contains(where: \.isNewline) else {
                    throw HTTPError(.badRequest, message: "Use an alias of up to 60 characters.")
                }
                try await services.watchHistory.setAlias(personID: id, alias: trimmed.isEmpty ? nil : trimmed)
                await services.activity.namesChanged()
                await services.audit.record("users.alias_set", detail: "\(id)", ip: context.clientIP)
            }
            if let hidden = body.hidden {
                try await services.watchHistory.setHidden(personID: id, hidden: hidden)
                await services.audit.record(hidden ? "users.hidden" : "users.shown", detail: "\(id)", ip: context.clientIP)
            }
            if let name = body.name {
                let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                guard (1...100).contains(trimmed.count) else { throw HTTPError(.badRequest, message: "Use a name of 1 to 100 characters.") }
                try await services.watchHistory.rename(personID: id, name: trimmed)
                await services.activity.namesChanged()
            }
        } catch WatchHistoryError.notFound {
            throw HTTPError(.notFound)
        }
        return Response(status: .noContent)
    }

    /// A Silo title's poster, through a fresh link from Silo.
    group.get("stats/poster/{server}/{item}") { _, context -> Response in
        let server = try context.parameters.require("server")
        let item = try context.parameters.require("item")
        guard item.count <= 100, SiloClient.isSafeID(item) else { throw HTTPError(.badRequest) }
        guard let connection = await services.board.statuses[server]?.activeConnection else { throw HTTPError(.notFound) }
        let key = "\(server)|\(item)"
        let image: HTTPResponseData
        do {
            var path = await posterLinks.path(key)
            if path == nil {
                // A title with no poster, or a failed lookup, is remembered too ("") so a long
                // History list doesn't ask Silo again for every row on every visit.
                path = (try? await services.servers.siloPosterImage(serverID: server, itemID: item, connection: connection)) ?? ""
                await posterLinks.store(key, path ?? "")
            }
            guard let path, !path.isEmpty else { throw HTTPError(.notFound) }
            image = try await services.servers.poster(serverID: server, path: path, connection: connection)
        } catch {
            throw HTTPError(.notFound)
        }
        let type = image.headers.first { $0.name.lowercased() == "content-type" }?.value ?? "image/jpeg"
        guard type.lowercased().hasPrefix("image/"), !type.lowercased().contains("svg") else { throw HTTPError(.notFound) }
        return Response(
            status: .ok,
            headers: [.contentType: type, .cacheControl: "private, max-age=86400"],
            body: .init(byteBuffer: ByteBuffer(bytes: image.body))
        )
    }
}
