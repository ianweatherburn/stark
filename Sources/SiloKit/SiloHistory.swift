import Foundation
import StarkCore

/// `GET /api/v2/admin/playback-history`: Silo's finished plays, newest ended first.
public struct SiloHistoryPage: Decodable, Sendable {
    public struct Page: Decodable, Sendable {
        public var has_more: Bool?
        public var next_cursor: String?
    }
    public var items: [SiloHistoryEntry]
    public var page: Page?
}

/// One finished play. Silo measures watch and pause time itself.
public struct SiloHistoryEntry: Decodable, Sendable {
    public var session_id: String
    public var user_id: String?
    public var username: String?
    public var profile_name: String?
    public var media_item_id: String?
    public var media_title: String?
    public var media_type: String?
    public var series_title: String?
    public var season_number: Int?
    public var episode_number: Int?
    public var library_id: String?
    public var library_name: String?
    public var started_at: String?
    public var ended_at: String?
    public var completed: Bool?
    public var duration_seconds: Double?
    public var played_seconds: Double?
    public var paused_seconds: Double?
    public var end_position_seconds: Double?
    public var play_method: String?
    public var adaptation_reasons: [String]?
    public var video_decision: String?
    public var source_resolution: String?
    public var target_resolution: String?
    public var target_bitrate_kbps: Int?
    public var source_bitrate_kbps: Int?
    public var client_name: String?
    public var device_platform: String?
    public var client_ip: String?
    public var stream_location: String?

    public var startedAt: Date? { started_at.flatMap(SiloClient.parseDate) }
    public var endedAt: Date? { ended_at.flatMap(SiloClient.parseDate) }

    public var decision: NowPlayingSession.Decision {
        switch play_method {
        case "direct": .directPlay
        case "remux", "direct_stream": .directStream
        case "transcode": .transcode
        default: video_decision == "transcode" ? .transcode : .unknown
        }
    }
}

/// `GET /api/v2/admin/users`.
public struct SiloUserPage: Decodable, Sendable {
    public struct User: Decodable, Sendable {
        public var id: String
        public var username: String?
        public var email: String?
        public var is_owner: Bool?
    }
    public var items: [User]
    public var page: SiloHistoryPage.Page?
}

extension SiloClient {
    /// One page of finished plays that ended at or after `endedAfter`.
    public func playbackHistory(endedAfter: Date?, cursor: String?, limit: Int = 200) async throws -> SiloHistoryPage {
        var components = URLComponents(url: baseURL.appending(path: "api/v2/admin/playback-history"), resolvingAgainstBaseURL: false)!
        var items = [URLQueryItem(name: "limit", value: String(limit))]
        if let endedAfter { items.append(URLQueryItem(name: "ended_after", value: ISO8601DateFormatter().string(from: endedAfter))) }
        if let cursor { items.append(URLQueryItem(name: "cursor", value: cursor)) }
        components.queryItems = items
        let response = try await transport.send(HTTPRequestData(url: components.url!, headers: authHeaders(), timeout: .seconds(30)))
        try ServerClientError.check(response)
        return try JSONDecoder().decodeBody(SiloHistoryPage.self, from: response)
    }

    /// Every account on the server, for names and emails.
    public func users() async throws -> [SiloUserPage.User] {
        var all: [SiloUserPage.User] = []
        var cursor: String?
        repeat {
            var components = URLComponents(url: baseURL.appending(path: "api/v2/admin/users"), resolvingAgainstBaseURL: false)!
            components.queryItems = [URLQueryItem(name: "limit", value: "200")] + (cursor.map { [URLQueryItem(name: "cursor", value: $0)] } ?? [])
            let response = try await transport.send(HTTPRequestData(url: components.url!, headers: authHeaders(), timeout: .seconds(15)))
            try ServerClientError.check(response)
            let page = try JSONDecoder().decodeBody(SiloUserPage.self, from: response)
            all += page.items
            cursor = page.page?.has_more == true ? page.page?.next_cursor : nil
        } while cursor != nil && all.count < 10_000
        return all
    }
}
