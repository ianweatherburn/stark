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
    var user_id: String?
    var username: String?
    var profile_name: String?
    var adaptation_reasons: [String]?
    var source_video_height: Int?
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
    /// The subtitle the session delivers; nil when none (or Silo didn't record it).
    var subtitle: Subtitle?

    struct Subtitle: Decodable {
        var codec: String?
        var delivery: String?
        var format: String?
        var language: String?
        var forced: Bool?
        var hearing_impaired: Bool?
        var source: String?
    }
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
                name: PlayFacts.decodedName(item.client_label ?? item.client_name),
                product: PlayFacts.decodedName(item.client_name),
                version: item.client_version,
                platform: PlayFacts.decodedName(item.device_platform),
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
            subtitles: item.subtitle.map(Self.subtitleTrack),
            bitrateKbps: item.stream_bitrate_kbps ?? item.source_bitrate_kbps,
            location: item.stream_location == "local" ? "lan" : (item.stream_location == "remote" ? "wan" : nil),
            hardwareTranscode: videoTranscoding ? (item.transcode_hw_accel.map { !$0.isEmpty && $0 != "none" }) : nil,
            posterPath: item.poster_url.flatMap(posterPath),
            startedAt: item.started_at.flatMap(parseDate),
            facts: PlayFacts(
                userID: item.user_id,
                userName: item.username,
                profileName: item.profile_name.flatMap { $0 == item.username ? nil : $0 },
                seriesTitle: item.media_type == "episode" ? item.series_title : nil,
                season: item.media_type == "episode" ? item.season_number : nil,
                episode: item.media_type == "episode" ? item.episode_number : nil,
                sourceResolution: item.source_video_height.map(PlayFacts.resolution(height:)) ?? PlayFacts.normalizedResolution(item.source_video_resolution),
                outputResolution: videoTranscoding
                    ? PlayFacts.normalizedResolution(item.target_resolution)
                    : (item.source_video_height.map(PlayFacts.resolution(height:)) ?? PlayFacts.normalizedResolution(item.source_video_resolution)),
                transcodeReasons: item.adaptation_reasons.map { $0.map(Self.reasonLabel) }.flatMap { $0.isEmpty ? nil : $0 }
            )
        )
    }

    /// A Silo subtitle as Now Playing shows it: "SRT (forced, external)", with "Burned in" or the
    /// format it's converted to when that differs.
    static func subtitleTrack(_ subtitle: SiloPlaybackSession.Subtitle) -> NowPlayingSession.Track {
        let codec = subtitleFormat(subtitle.codec)
        let notes = [subtitle.forced == true ? "forced" : nil, subtitle.hearing_impaired == true ? "SDH" : nil,
                     subtitle.source == "external" ? "external file" : subtitle.source == "downloaded" ? "downloaded" : nil].compactMap { $0 }
        let source = [codec ?? "Subtitles", notes.isEmpty ? nil : "(\(notes.joined(separator: ", ")))"].compactMap { $0 }.joined(separator: " ")
        let burned = subtitle.delivery == "burn_in"
        let converted = subtitleFormat(subtitle.format).flatMap { $0 == codec ? nil : $0 }
        return .init(source: source, output: burned ? "Burned in" : converted, transcoding: burned, language: subtitle.language)
    }

    static func subtitleFormat(_ codec: String?) -> String? {
        guard let codec = codec?.lowercased(), !codec.isEmpty else { return nil }
        switch codec {
        case "subrip", "srt": return "SRT"
        case "ass", "ssa": return codec.uppercased()
        case "webvtt", "vtt": return "WebVTT"
        case "hdmv_pgs_subtitle", "pgs", "pgssub": return "PGS"
        case "dvd_subtitle", "dvdsub", "vobsub": return "VobSub"
        case "mov_text", "tx3g": return "TX3G"
        default: return codec.uppercased()
        }
    }

    /// Silo's adaptation reason codes, such as `video_codec_unsupported`, in words. Silo
    /// doesn't publish a fixed list, so any code is turned into a readable phrase.
    public static func reasonLabel(_ code: String) -> String {
        let acronyms = ["hdr": "HDR", "sdr": "SDR", "hevc": "HEVC", "h264": "H.264", "h265": "H.265", "av1": "AV1", "vp9": "VP9",
                        "aac": "AAC", "ac3": "AC3", "eac3": "E-AC3", "dts": "DTS", "truehd": "TrueHD", "pgs": "PGS", "srt": "SRT",
                        "ass": "ASS", "4k": "4K", "hls": "HLS"]
        let words = code.lowercased().split(whereSeparator: { $0 == "_" || $0 == "-" || $0 == " " }).map { acronyms[String($0)] ?? String($0) }
        guard let first = words.first else { return code }
        return ([first.prefix(1).uppercased() + first.dropFirst()] + words.dropFirst()).joined(separator: " ")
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
