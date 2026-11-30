import Foundation
import StarkCore

/// `GET /api/v2/admin/sessions`: Silo's live playback sessions (admin key).
struct SiloSessionsPage: Decodable {
    var items: [SiloPlaybackSession]
}

/// The fields of Silo's `AdminPlaybackSession` that Now Playing shows.
struct SiloPlaybackSession: Decodable {
    var session_id: String
    var media_item_id: String?
    var username: String?
    var profile_name: String?
    var media_title: String?
    var media_type: String?
    var series_title: String?
    var season_number: Int?
    var episode_number: Int?
    var is_paused: Bool?
    var position_seconds: Double?
    var file_duration: Double?
    var client_name: String?
    var client_label: String?
    var client_version: String?
    var source_audio_language: String?
    var device_platform: String?
    var client_ip: String?
    var stream_location: String?
    var effective_play_method: String?
    var play_method: String?
    var video_decision: String?
    var audio_decision: String?
    var source_video_resolution: String?
    var source_video_codec: String?
    var target_resolution: String?
    var target_video_codec: String?
    var source_audio_codec: String?
    var source_audio_channels: Int?
    var target_audio_codec: String?
    var target_audio_channels: Int?
    var transcode_audio: Bool?
    var source_container: String?
    var output_container: String?
    var stream_bitrate_kbps: Int?
    var source_bitrate_kbps: Int?
    var transcode_hw_accel: String?
    var poster_url: String?
    var started_at: String?
}

extension SiloClient {
    /// What is playing now, up to 200 sessions.
    public func sessions(serverID: String, posterPath: (String) -> String?) async throws -> [NowPlayingSession] {
        var components = URLComponents(url: baseURL.appending(path: "api/v2/admin/sessions"), resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "limit", value: "200")]
        let response = try await transport.send(HTTPRequestData(url: components.url!, headers: authHeaders(), timeout: .seconds(6)))
        try ServerClientError.check(response)
        let page = try JSONDecoder().decodeBody(SiloSessionsPage.self, from: response)
        return page.items.map { Self.session(from: $0, serverID: serverID, posterPath: posterPath) }
    }

    func authHeaders(accept: String = "application/json") -> [(name: String, value: String)] {
        var headers: [(name: String, value: String)] = [("Accept", accept)]
        if let apiKey { headers.append(("Authorization", "Bearer \(apiKey)")) }
        return headers
    }

    static func session(from item: SiloPlaybackSession, serverID: String, posterPath: (String) -> String?) -> NowPlayingSession {
        let method = item.effective_play_method ?? item.play_method
        let decision: NowPlayingSession.Decision = switch method {
        case "direct": .directPlay
        case "remux", "direct_stream": .directStream
        case "transcode": .transcode
        default: .unknown
        }
        let videoTranscoding = item.video_decision == "transcode" || decision == .transcode
        let audioTranscoding = item.transcode_audio == true || item.audio_decision == "transcode"
        let subtitle: String?
        if item.media_type == "episode" {
            var parts: [String] = []
            if let series = item.series_title { parts.append(series) }
            if let season = item.season_number, let episode = item.episode_number { parts.append("S\(season) E\(episode)") }
            subtitle = parts.isEmpty ? nil : parts.joined(separator: " · ")
        } else {
            subtitle = nil
        }
        func join(_ parts: String?...) -> String? {
            let joined = parts.compactMap { $0?.isEmpty == false ? $0 : nil }.joined(separator: " ")
            return joined.isEmpty ? nil : joined
        }
        let user = [item.username, item.profile_name.flatMap { $0 == item.username ? nil : $0 }]
            .compactMap { $0 }.joined(separator: " · ")
        return NowPlayingSession(
            id: "\(serverID):\(item.session_id)",
            serverID: serverID,
            mediaID: item.media_item_id,
            user: user.isEmpty ? "Unknown user" : user,
            title: item.media_title?.isEmpty == false ? item.media_title! : "Untitled",
            subtitle: subtitle,
            mediaType: item.media_type?.isEmpty == false ? item.media_type : nil,
            state: item.is_paused == true ? .paused : .playing,
            positionSeconds: item.position_seconds,
            durationSeconds: item.file_duration,
            player: .init(
                name: item.client_label ?? item.client_name,
                product: item.client_name,
                version: item.client_version,
                platform: item.device_platform,
                address: item.client_ip,
                local: item.stream_location.map { $0 == "local" }
            ),
            decision: decision,
            video: join(item.source_video_resolution, item.source_video_codec?.uppercased()).map {
                .init(source: $0, output: videoTranscoding ? join(item.target_resolution, item.target_video_codec?.uppercased()) : nil, transcoding: videoTranscoding)
            },
            audio: join(item.source_audio_codec?.uppercased(), item.source_audio_channels.map(channelLabel)).map {
                .init(source: $0, output: audioTranscoding ? join(item.target_audio_codec?.uppercased(), item.target_audio_channels.map(channelLabel)) : nil, transcoding: audioTranscoding, language: item.source_audio_language)
            },
            container: item.source_container.map {
                .init(source: $0.uppercased(), output: item.output_container?.uppercased(), transcoding: item.output_container != nil && item.output_container != $0)
            },
            bitrateKbps: item.stream_bitrate_kbps ?? item.source_bitrate_kbps,
            location: item.stream_location == "local" ? "lan" : (item.stream_location == "remote" ? "wan" : nil),
            hardwareTranscode: videoTranscoding ? (item.transcode_hw_accel.map { !$0.isEmpty && $0 != "none" }) : nil,
            posterPath: item.poster_url.flatMap(posterPath),
            startedAt: item.started_at.flatMap(parseDate)
        )
    }

    /// RFC 3339, with or without fractional seconds.
    static func parseDate(_ text: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: text) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: text)
    }

    static func channelLabel(_ channels: Int) -> String {
        switch channels {
        case 1: "Mono"
        case 2: "Stereo"
        case 6: "5.1"
        case 8: "7.1"
        default: "\(channels) ch"
        }
    }

    /// Fetches a poster from this server. Only same-server API paths are allowed.
    public func image(path: String) async throws -> HTTPResponseData {
        guard Self.isImagePath(path), let url = URL(string: path, relativeTo: baseURL)?.absoluteURL,
              url.host() == baseURL.host(), url.port == baseURL.port, url.scheme == baseURL.scheme
        else { throw ServerClientError.notFound }
        let response = try await transport.send(HTTPRequestData(url: url, headers: authHeaders(accept: "image/*"), timeout: .seconds(8)))
        try ServerClientError.check(response)
        return response
    }

    /// A path on the Silo server, such as `/api/v2/...?sig=...`. No scheme, host or `..`.
    public static func isImagePath(_ path: String) -> Bool {
        path.hasPrefix("/api/") && !path.hasPrefix("//") && !path.contains("..") && !path.contains("://") && !path.contains("\\")
    }
}
