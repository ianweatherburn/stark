import Foundation
import Hummingbird
import HTTPTypes
import NIOCore
import PlexKit
import StarkCore

// MARK: - API bodies

struct EventsResponse: ResponseCodable {
    var events: [EventRecord]
}

struct ActivityResponse: ResponseCodable {
    var servers: [ServerActivity]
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
}

struct UpdateNotificationSettingsRequest: Decodable {
    var appriseKey: String
    var appriseTag: String?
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
                let route = routes[kind] ?? AlertRoute()
                return AlertSetting(kind: kind.rawValue, label: kind.label, help: kind.help, source: kind.source.rawValue, apprise: route.apprise, events: route.events)
            },
            appriseConfigured: services.notifier.isConfigured
        )
    }

    group.get("settings/alerts") { _, _ in await alertSettings() }

    group.put("settings/alerts") { request, context in
        let body = try await request.decode(as: UpdateAlertSettingsRequest.self, context: context)
        _ = try await services.alerts.update(body.alerts)
        await services.audit.record("alerts.changed", ip: context.clientIP)
        return await alertSettings()
    }

    group.get("events/alerts") { _, _ in
        EventsResponse(events: try await services.alerts.recentEvents())
    }

    group.delete("events/alerts") { _, context -> Response in
        try await services.alerts.clearEvents()
        await services.audit.record("events.cleared", ip: context.clientIP)
        return Response(status: .noContent)
    }

    group.get("activity") { _, _ in
        ActivityResponse(servers: await services.activityBoard.snapshot)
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
            appriseTag: settings.appriseTag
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
        try await services.notifier.save(NotificationSettings(appriseKey: key, appriseTag: tag?.isEmpty == false ? tag : nil))
        await services.audit.record("notifications.changed", ip: context.clientIP)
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
