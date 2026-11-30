import Foundation
import Hummingbird
import HTTPTypes
import NIOCore
import StarkCore

struct PauseSessionRequest: Decodable {
    /// Stark's session id, `<server id>:<server's session id>`.
    var sessionId: String
    var paused: Bool
}

struct MessageSessionRequest: Decodable {
    var sessionId: String
    var message: String
}

/// Resource charts, logs, and pausing and messaging streams.
func addMonitoringRoutes(_ group: RouterGroup<StarkRequestContext>, _ services: StarkServices) {
    @Sendable func connection(_ id: String) async throws -> ServerConnection {
        guard let connection = await services.board.statuses[id]?.activeConnection else {
            throw HTTPError(.serviceUnavailable, message: "Stark can't reach this server right now.")
        }
        return connection
    }

    @Sendable func readable(_ error: any Error) -> HTTPError {
        if let error = error as? HTTPError { return error }
        if let error = error as? UserFacingError { return HTTPError(HTTPResponse.Status(code: error.status), message: error.message) }
        switch error as? ServerClientError {
        case .notFound: return HTTPError(.notFound, message: "The server doesn't have this stream or item any more.")
        case .unauthorized, .forbidden: return HTTPError(.badGateway, message: "The server refused Stark's credentials for this.")
        default: return HTTPError(.badGateway, message: "The server didn't answer: \(error)")
        }
    }

    /// The server's own session id from Stark's `<server id>:<session id>`.
    @Sendable func sessionID(_ value: String, server id: String) throws -> String {
        let prefix = "\(id):"
        guard value.hasPrefix(prefix), value.count <= 300 else { throw HTTPError(.badRequest, message: "That stream isn't on this server.") }
        return String(value.dropFirst(prefix.count))
    }

    /// CPU, memory, network, GPU and disk readings. `after` (the last report's cursor) returns
    /// only readings added or changed since.
    group.get("servers/{id}/resources") { request, context -> ResourceReport in
        let id = try context.parameters.require("id")
        let after = request.uri.queryParameters.get("after").flatMap { Int($0) }
        return try await services.resources.report(serverID: id, after: after)
    }

    /// Plex conversions (Optimize, Downloads, Sync). Read only while the Servers page asks.
    group.get("servers/{id}/conversions") { _, context -> ConversionsResponse in
        let id = try context.parameters.require("id")
        guard let status = await services.board.statuses[id] else { throw HTTPError(.notFound) }
        guard status.kind == .plex else { return ConversionsResponse(supported: false, count: 0, items: []) }
        guard let connection = status.activeConnection else { return ConversionsResponse(supported: true, count: 0, items: [], problem: "Offline") }
        do {
            let found = try await services.servers.conversions(serverID: id, connection: connection) ?? []
            return ConversionsResponse(
                supported: true, count: found.count,
                items: found.map { ConversionsResponse.Item(progress: $0.progress, speed: $0.speed) }
            )
        } catch {
            return ConversionsResponse(supported: true, count: 0, items: [], problem: "\(error)")
        }
    }

    /// The last 12 hours, 24 hours or 7 days, from Stark's own per-minute history. Reads no server.
    group.get("servers/{id}/resources/history") { request, context -> ResourceHistory in
        let id = try context.parameters.require("id")
        let hours = request.uri.queryParameters.get("hours").flatMap { Int($0) } ?? 12
        return try await services.resources.history(serverID: id, hours: hours)
    }

    /// Log lines. `after` is the id of the newest line the page has.
    group.get("servers/{id}/logs") { request, context -> LogReport in
        let id = try context.parameters.require("id")
        let after = request.uri.queryParameters.get("after").map { String($0.prefix(200)) }
        do {
            return try await services.logs.report(serverID: id, after: after)
        } catch ServerClientError.notFound {
            throw HTTPError(.notFound)
        }
    }

    /// Plex's log files as a zip.
    group.get("servers/{id}/logs/archive") { _, context -> Response in
        let id = try context.parameters.require("id")
        let archive: HTTPResponseData
        do {
            archive = try await services.servers.plexLogArchive(serverID: id, connection: try await connection(id))
        } catch {
            throw readable(error)
        }
        await services.audit.record("logs.downloaded", detail: id, ip: context.clientIP)
        let stamp = ISO8601DateFormatter().string(from: Date()).prefix(10)
        return Response(
            status: .ok,
            headers: [
                .contentType: "application/zip",
                .contentDisposition: "attachment; filename=\"plex-logs-\(stamp).zip\"",
                .cacheControl: "no-store",
            ],
            body: .init(byteBuffer: ByteBuffer(bytes: archive.body))
        )
    }

    /// Pauses or resumes a stream (Silo).
    group.post("servers/{id}/sessions/pause") { request, context -> Response in
        let id = try context.parameters.require("id")
        let body = try await request.decode(as: PauseSessionRequest.self, context: context)
        let session = try sessionID(body.sessionId, server: id)
        do {
            try await services.servers.setPaused(serverID: id, sessionID: session, paused: body.paused, connection: try await connection(id))
        } catch {
            throw readable(error)
        }
        await services.audit.record(body.paused ? "stream.paused" : "stream.resumed", detail: body.sessionId, ip: context.clientIP)
        // The player applies the command a moment later.
        Task {
            try? await Task.sleep(for: .seconds(1))
            await services.activity.pollNow(serverID: id)
        }
        return Response(status: .noContent)
    }

    /// Shows a message on a player (Silo).
    group.post("servers/{id}/sessions/message") { request, context -> Response in
        let id = try context.parameters.require("id")
        let body = try await request.decode(as: MessageSessionRequest.self, context: context)
        let session = try sessionID(body.sessionId, server: id)
        let text = body.message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...500).contains(text.count) else { throw HTTPError(.badRequest, message: "Write a message of up to 500 characters.") }
        do {
            try await services.servers.sendMessage(serverID: id, sessionID: session, text: text, connection: try await connection(id))
        } catch {
            throw readable(error)
        }
        await services.audit.record("stream.messaged", detail: body.sessionId, ip: context.clientIP)
        return Response(status: .noContent)
    }
}

struct ConversionsResponse: ResponseCodable {
    struct Item: Codable, Sendable {
        var progress: Double?
        var speed: Double?
    }
    /// False for Silo, which has no background conversions.
    var supported: Bool
    var count: Int
    var items: [Item]
    var problem: String?
}
