import Foundation
import Hummingbird
import HTTPTypes
import NIOCore
import PlexKit
import StarkCore

// MARK: - API bodies

struct EventsResponse: ResponseCodable {
    var events: [EventRecord]
    /// The `before` value for the next, older page; absent on the last page.
    var next: Int?
}

extension EventsResponse {
    /// The start of a period, as History and Insights count them; nil for all time.
    static func since(period: String?, now: Date = Date()) -> Date? {
        let days: Double? = switch period {
        case "day": 1
        case "week": 7
        case "month": 30
        case "quarter": 90
        case "year": 365
        default: nil
        }
        return days.map { now.addingTimeInterval(-$0 * 86400) }
    }
}

struct ActivityResponse: ResponseCodable {
    var servers: [ServerActivity]
}

struct MediaDetailsResponse: ResponseCodable {
    var details: MediaDetails
}

struct PersonCreditsResponse: ResponseCodable {
    var person: PersonCredits
}

struct StopSessionRequest: Decodable {
    /// Stark's session id, `<server id>:<server's session id>`.
    var sessionId: String
    var reason: String?
}

struct AlertSetting: Codable, Sendable {
    var kind: String
    var label: String
    var help: String
    /// `streams`, `health` or `plexWebhook`.
    var source: String
    var apprise: Bool
    var events: Bool
}

struct AlertSettingsResponse: ResponseCodable {
    var alerts: [AlertSetting]
    var appriseConfigured: Bool
    /// How long new-media alerts wait to be grouped.
    var newMediaGrouping: NewMediaGrouping
}

struct UpdateAlertSettingsRequest: Decodable {
    var alerts: [String: AlertRoute]
}

struct PlexWebhookServerState: Codable, Sendable {
    var id: String
    var name: String
    var hasPlexPass: Bool
    var lastReceivedAt: Date?
    var lastEvent: String?
}

struct PlexWebhookSettingsResponse: ResponseCodable {
    /// The webhook path, including the secret. The web app puts the address in front.
    var path: String
    /// `STARK_PUBLIC_ORIGIN`, when set.
    var publicOrigin: String?
    var servers: [PlexWebhookServerState]
}

struct NotificationSettingsResponse: ResponseCodable {
    var appriseConfigured: Bool
    var appriseUrl: String?
    var appriseKey: String
    var appriseTag: String?
    var attachPosters: Bool
}

struct UpdateNotificationSettingsRequest: Decodable {
    var appriseKey: String
    var appriseTag: String?
    /// Left out: keep the current choice.
    var attachPosters: Bool?
}

struct AttachPostersRequest: Decodable {
    var attachPosters: Bool
}

struct TestNotificationResponse: ResponseCodable {
    var sent: Bool
    var message: String
}

// MARK: - Receiver (public, secret in the path)

/// Largest webhook Stark accepts. Plex's JSON is a few kilobytes and its poster under 1 MB.
let maxWebhookBytes = 4 * 1024 * 1024

func addWebhookReceiver(_ api: RouterGroup<StarkRequestContext>, _ services: StarkServices) {
    /// Plex Media Server posts here. The secret in the path is the only proof the request comes
    /// from Plex, because Plex doesn't sign webhooks. A wrong secret gets a plain 404, and
    /// repeated wrong secrets from one address are locked out.
    api.post("webhooks/plex/{secret}") { request, context -> Response in
        let ip = context.clientIP
        if let wait = await services.webhookLimiter.retryAfter(ip) {
            throw HTTPError(.tooManyRequests, headers: [.retryAfter: "\(wait)"])
        }
        let secret = try context.parameters.require("secret")
        guard await services.plexWebhooks.matches(secret: secret) else {
            await services.webhookLimiter.recordFailure(ip)
            await services.audit.record("webhook.secret_rejected", ip: ip)
            throw HTTPError(.notFound)
        }
        let buffer: ByteBuffer
        do {
            buffer = try await request.body.collect(upTo: maxWebhookBytes)
        } catch {
            throw HTTPError(.contentTooLarge, message: "Webhook too large.")
        }
        let payload: PlexWebhookPayload
        do {
            payload = try PlexWebhookParser.parse(
                body: Data(buffer.readableBytesView),
                contentType: request.headers[.contentType] ?? ""
            )
        } catch {
            services.logger.warning("Rejected a Plex webhook from \(ip): \(error)")
            throw HTTPError(.badRequest, message: String(describing: error))
        }
        try await services.plexWebhooks.receive(payload)
        return Response(status: .ok)
    }
}

// MARK: - Settings (signed in)

func addWebhookSettingsRoutes(_ group: RouterGroup<StarkRequestContext>, _ services: StarkServices) {
    @Sendable func webhookSettings() async throws -> PlexWebhookSettingsResponse {
        let secret = try await services.plexWebhooks.secret()
        let last = try await services.plexWebhooks.lastReceived()
        let plexServers = try await services.servers.all().filter { $0.kind == .plex }
        return PlexWebhookSettingsResponse(
            path: PlexWebhookService.path(for: secret),
            publicOrigin: services.configuration.publicOrigin,
            servers: plexServers.map {
                PlexWebhookServerState(
                    id: $0.id, name: $0.displayName, hasPlexPass: $0.details.hasPlexPass ?? false,
                    lastReceivedAt: last[$0.id]?.at, lastEvent: last[$0.id]?.event
                )
            }
        )
    }

    group.get("settings/webhooks/plex") { _, _ in try await webhookSettings() }

    group.post("settings/webhooks/plex/secret") { _, context in
        try await services.plexWebhooks.regenerateSecret()
        await services.audit.record("webhook.secret_regenerated", ip: context.clientIP)
        return try await webhookSettings()
    }

    @Sendable func alertSettings() async -> AlertSettingsResponse {
        let routes = await services.alerts.routes()
        return AlertSettingsResponse(
            alerts: AlertKind.allCases.map { kind in
                let route = routes[kind] ?? kind.defaultRoute
                return AlertSetting(kind: kind.rawValue, label: kind.label, help: kind.help, source: kind.source.rawValue, apprise: route.apprise, events: route.events)
            },
            appriseConfigured: services.notifier.isConfigured,
            newMediaGrouping: await services.newMedia.grouping()
        )
    }

    group.get("settings/alerts") { _, _ in await alertSettings() }

    group.put("settings/alerts/grouping") { request, context in
        let body = try await request.decode(as: NewMediaGrouping.self, context: context)
        try await services.newMedia.setGrouping(body)
        await services.audit.record("alerts.grouping_changed", ip: context.clientIP)
        return await alertSettings()
    }

    group.put("settings/alerts") { request, context in
        let body = try await request.decode(as: UpdateAlertSettingsRequest.self, context: context)
        _ = try await services.alerts.update(body.alerts)
        await services.audit.record("alerts.changed", ip: context.clientIP)
        return await alertSettings()
    }

    /// Events, newest first, a page at a time. `?server=` keeps one server's and Stark's own,
    /// `?period=` (day, week, month, quarter, year or all) keeps recent ones, and `?before=` is the
    /// previous page's `next`.
    group.get("events/alerts") { request, context in
        let query = request.uri.queryParameters
        let server = query.get("server").map { String($0.prefix(100)) }
        let since = EventsResponse.since(period: query.get("period"))
        let before = query.get("before").flatMap { Int($0) }
        let limit = EventFeed.limit
        // The page is cut before filtering by reach, so `next` follows the stored events.
        func page(_ events: [EventRecord], keep: (EventRecord) -> Bool = { _ in true }) -> EventsResponse {
            EventsResponse(events: events.filter(keep), next: events.count == limit ? events.last?.id : nil)
        }
        guard let principal = context.principal, let person = services.ownPerson(context) else {
            return page(try await services.alerts.recentEvents(limit: limit, serverID: server, since: since, before: before))
        }
        if await services.users.allows(principal, .permission(.everyoneEvents)) {
            // Every event about their servers, and Stark's own.
            let reach = await services.users.servers(personID: person)
            return page(try await services.alerts.recentEvents(limit: limit, serverID: server, since: since, before: before)) {
                $0.serverID.map(reach.contains) ?? true
            }
        }
        return page(try await services.alerts.recentEvents(limit: limit, serverID: server, personID: person, since: since, before: before))
    }

    group.delete("events/alerts") { request, context -> Response in
        let server = request.uri.queryParameters.get("server").map { String($0.prefix(100)) }
        try await services.alerts.clearEvents(serverID: server)
        await services.audit.record("events.cleared", detail: server, ip: context.clientIP)
        return Response(status: .noContent)
    }

    group.get("activity") { _, context in
        ActivityResponse(servers: await services.visible(activity: services.activityBoard.snapshot, context))
    }

    @Sendable func connection(_ id: String) async throws -> ServerConnection {
        guard let connection = await services.board.statuses[id]?.activeConnection else {
            throw HTTPError(.serviceUnavailable, message: "Stark can't reach this server right now.")
        }
        return connection
    }

    @Sendable func readable(_ error: any Error) -> HTTPError {
        if let error = error as? HTTPError { return error }
        switch error as? ServerClientError {
        case .notFound: return HTTPError(.notFound, message: "The server doesn't have this item any more.")
        case .unauthorized, .forbidden: return HTTPError(.badGateway, message: "The server refused Stark's credentials for this.")
        default: return HTTPError(.badGateway, message: "The server didn't answer: \(error)")
        }
    }

    /// Media Details for an item on a server: file, streams, people and summary.
    group.get("servers/{id}/items/{itemId}") { _, context -> MediaDetailsResponse in
        let id = try context.parameters.require("id")
        let itemID = try context.parameters.require("itemId")
        guard itemID.count <= 200 else { throw HTTPError(.badRequest) }
        do {
            let details = try await services.servers.mediaDetails(serverID: id, itemID: itemID, connection: try await connection(id))
            // The server just said what your rating is: keep Stark's copy in step.
            if let status = await services.board.statuses[id] { await services.ratings.noteFromServer(status, details: details) }
            await services.ratings.noteParents(serverID: id, itemID: itemID, parents: details.parents)
            return MediaDetailsResponse(details: details)
        } catch {
            throw readable(error)
        }
    }

    /// The movies and shows on a server that a person appears in.
    group.get("servers/{id}/people/{personId}") { request, context -> PersonCreditsResponse in
        let id = try context.parameters.require("id")
        let personID = try context.parameters.require("personId")
        guard personID.count <= 200 else { throw HTTPError(.badRequest) }
        let name = String((request.uri.queryParameters.get("name") ?? "").prefix(200))
        // Only a photo address Stark itself made for this server is passed back.
        let photo = request.uri.queryParameters.get("photo").flatMap { value in
            value.hasPrefix("/api/servers/\(id)/poster?") && value.count < 2048 ? value : nil
        }
        do {
            let credits = try await services.servers.credits(serverID: id, personID: personID, name: name, photoPath: photo, connection: try await connection(id))
            return PersonCreditsResponse(person: credits)
        } catch {
            throw readable(error)
        }
    }

    /// Stops a stream. Plex needs Plex Pass for this; the player shows the reason.
    group.post("servers/{id}/sessions/stop") { request, context -> Response in
        let id = try context.parameters.require("id")
        let body = try await request.decode(as: StopSessionRequest.self, context: context)
        let prefix = "\(id):"
        guard body.sessionId.hasPrefix(prefix), body.sessionId.count <= 300 else { throw HTTPError(.badRequest, message: "That stream isn't on this server.") }
        let sessionID = String(body.sessionId.dropFirst(prefix.count))
        let reason = String((body.reason ?? "").trimmingCharacters(in: .whitespacesAndNewlines).prefix(500))
        let server = try await services.servers.server(id: id)
        do {
            try await services.servers.stopSession(
                serverID: id, sessionID: sessionID,
                reason: reason.isEmpty ? "The server owner stopped this stream." : reason,
                connection: try await connection(id)
            )
        } catch let error as ServerClientError where server?.kind == .plex && (error == .unauthorized || error == .forbidden) {
            throw HTTPError(.forbidden, message: "Plex refused. Stopping streams on Plex needs Plex Pass.")
        } catch {
            throw readable(error)
        }
        await services.audit.record("stream.stopped", detail: body.sessionId, ip: context.clientIP)
        await services.activity.pollNow(serverID: id)
        return Response(status: .noContent)
    }

    /// A poster for Now Playing, fetched from the server so its token never reaches the browser.
    group.get("servers/{id}/poster") { request, context -> Response in
        let id = try context.parameters.require("id")
        guard let path = request.uri.queryParameters.get("p"), path.count < 2048 else { throw HTTPError(.badRequest) }
        guard let connection = await services.board.statuses[id]?.activeConnection else { throw HTTPError(.notFound) }
        let image: HTTPResponseData
        do {
            image = try await services.servers.poster(serverID: id, path: path, connection: connection)
        } catch {
            throw HTTPError(.notFound)
        }
        let type = image.headers.first { $0.name.lowercased() == "content-type" }?.value ?? "image/jpeg"
        guard type.lowercased().hasPrefix("image/"), !type.lowercased().contains("svg") else { throw HTTPError(.notFound) }
        return Response(
            status: .ok,
            headers: [.contentType: type, .cacheControl: "private, max-age=3600"],
            body: .init(byteBuffer: ByteBuffer(bytes: image.body))
        )
    }

    @Sendable func notificationSettings() async -> NotificationSettingsResponse {
        let settings = await services.notifier.settings()
        return NotificationSettingsResponse(
            appriseConfigured: services.notifier.isConfigured,
            appriseUrl: services.notifier.appriseURL?.absoluteString,
            appriseKey: settings.appriseKey,
            appriseTag: settings.appriseTag,
            attachPosters: settings.attachPosters ?? false
        )
    }

    group.get("settings/notifications") { _, _ in await notificationSettings() }

    group.put("settings/notifications") { request, context in
        let body = try await request.decode(as: UpdateNotificationSettingsRequest.self, context: context)
        let key = body.appriseKey.trimmingCharacters(in: .whitespaces)
        guard NotificationSettings.isValidKey(key) else {
            throw HTTPError(.badRequest, message: "Use the Apprise configuration key: letters, numbers, dashes, dots and underscores, up to 64 characters.")
        }
        let tag = body.appriseTag?.trimmingCharacters(in: .whitespaces)
        if let tag, !tag.isEmpty, !NotificationSettings.isValidTag(tag) {
            throw HTTPError(.badRequest, message: "Use an Apprise tag of letters, numbers, dashes and underscores. Separate several tags with commas.")
        }
        let current = await services.notifier.settings().attachPosters ?? false
        let attach = body.attachPosters ?? current
        try await services.notifier.save(NotificationSettings(appriseKey: key, appriseTag: tag?.isEmpty == false ? tag : nil, attachPosters: attach))
        await services.audit.record("notifications.changed", ip: context.clientIP)
        return await notificationSettings()
    }

    /// Attach posters to Apprise alerts about a title, or stop.
    group.put("settings/notifications/posters") { request, context in
        let body = try await request.decode(as: AttachPostersRequest.self, context: context)
        var settings = await services.notifier.settings()
        settings.attachPosters = body.attachPosters
        try await services.notifier.save(settings)
        await services.audit.record("notifications.posters", detail: body.attachPosters ? "on" : "off", ip: context.clientIP)
        return await notificationSettings()
    }

    group.post("settings/notifications/test") { _, _ in
        let outcome = await services.notifier.send(StarkNotification(
            title: "Stark test notification",
            body: "Apprise is set up. Stark will send its alerts here.",
            severity: .info
        ))
        switch outcome {
        case .sent:
            return TestNotificationResponse(sent: true, message: "Sent. Check your notification services.")
        case .notConfigured:
            return TestNotificationResponse(sent: false, message: "Apprise isn't set up. Set STARK_APPRISE_URL and restart Stark (see the deployment guide).")
        case .failed(let detail):
            return TestNotificationResponse(sent: false, message: detail)
        }
    }
}
