import Foundation
import StarkCore

/// `GET /status/sessions`: what is playing on a Plex Media Server. The owner's token can read it
/// without Plex Pass.
struct PlexSessionsEnvelope: Decodable {
    struct Container: Decodable {
        var Metadata: [PlexSessionItem]?
    }
    var MediaContainer: Container
}

/// One playing item. Plex's fields vary by media type and release, so all are optional and
/// numbers are read leniently.
struct PlexSessionItem: Decodable {
    struct User: Decodable { var title: String? }
    struct Player: Decodable {
        var title: String?
        var product: String?
        var platform: String?
        var state: String?
        var address: String?
        var remotePublicAddress: String?
        var local: Lenient<Bool>?
        var machineIdentifier: String?
    }
    struct Session: Decodable {
        var id: String?
        var bandwidth: Lenient<Int>?
        var location: String?
    }
    struct TranscodeSession: Decodable {
        var videoDecision: String?
        var audioDecision: String?
        var speed: Lenient<Double>?
        var transcodeHwFullPipeline: Lenient<Bool>?
        var transcodeHwEncoding: String?
        var sourceVideoCodec: String?
        var sourceAudioCodec: String?
        var videoCodec: String?
        var audioCodec: String?
        var audioChannels: Lenient<Int>?
        var height: Lenient<Int>?
        var container: String?
        var sourceContainer: String?
    }
    struct Media: Decodable {
        var videoResolution: String?
        var videoCodec: String?
        var audioCodec: String?
        var audioChannels: Lenient<Int>?
        var bitrate: Lenient<Int>?
        var container: String?
        var selected: Lenient<Bool>?
    }

    var sessionKey: String?
    var type: String?
    var title: String?
    var grandparentTitle: String?
    var parentTitle: String?
    var index: Lenient<Int>?
    var parentIndex: Lenient<Int>?
    var year: Lenient<Int>?
    var viewOffset: Lenient<Double>?
    var duration: Lenient<Double>?
    var thumb: String?
    var parentThumb: String?
    var grandparentThumb: String?
    var User: User?
    var Player: Player?
    var Session: Session?
    var TranscodeSession: TranscodeSession?
    var Media: [Media]?
}

/// Reads a JSON value that Plex sometimes sends as a string or a 0/1 number.
public struct Lenient<Value: Decodable & Sendable>: Decodable, Sendable {
    public var value: Value?

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let direct = try? container.decode(Value.self) {
            value = direct
            return
        }
        if Value.self == Bool.self {
            if let number = try? container.decode(Int.self) { value = (number != 0) as? Value; return }
            if let text = try? container.decode(String.self) { value = ["1", "true"].contains(text.lowercased()) as? Value; return }
        }
        if let text = try? container.decode(String.self) {
            if Value.self == Int.self { value = Int(text) as? Value; return }
            if Value.self == Double.self { value = Double(text) as? Value; return }
        }
        if Value.self == Int.self, let number = try? container.decode(Double.self) { value = Int(number) as? Value; return }
        value = nil
    }
}

extension PlexMediaServerClient {
    /// What is playing now. `posterPath` builds Stark's address for a Plex image path.
    public func sessions(serverID: String, posterPath: (String) -> String?, timeout: Duration = .seconds(6)) async throws -> [NowPlayingSession] {
        let response = try await transport.send(HTTPRequestData(
            url: baseURL.appending(path: "status/sessions"),
            headers: identity.headers(token: token),
            timeout: timeout
        ))
        try ServerClientError.check(response)
        let items = try JSONDecoder().decodeBody(PlexSessionsEnvelope.self, from: response).MediaContainer.Metadata ?? []
        return items.map { Self.session(from: $0, serverID: serverID, posterPath: posterPath) }
    }

    static func session(from item: PlexSessionItem, serverID: String, posterPath: (String) -> String?) -> NowPlayingSession {
        let media = item.Media?.first { $0.selected?.value == true } ?? item.Media?.first
        let transcode = item.TranscodeSession
        let videoTranscoding = transcode?.videoDecision == "transcode"
        let audioTranscoding = transcode?.audioDecision == "transcode"
        let decision: NowPlayingSession.Decision
        if videoTranscoding {
            decision = .transcode
        } else if transcode != nil {
            decision = .directStream
        } else {
            decision = .directPlay
        }
        let state: NowPlayingSession.State = switch item.Player?.state {
        case "paused": .paused
        case "buffering": .buffering
        default: .playing
        }
        let subtitle: String? = switch item.type {
        case "episode":
            [item.grandparentTitle, episodeCode(season: item.parentIndex?.value, episode: item.index?.value)]
                .compactMap { $0 }.joined(separator: " · ")
        case "track":
            [item.grandparentTitle, item.parentTitle].compactMap { $0 }.joined(separator: " · ")
        default:
            item.year?.value.map(String.init)
        }
        let poster = (item.type == "episode" ? item.grandparentThumb : nil)
            ?? (item.type == "track" ? item.parentThumb : nil) ?? item.thumb
        let sourceVideo = [media?.videoResolution.map(resolutionLabel), media?.videoCodec?.uppercased()].compactMap { $0 }.joined(separator: " ")
        let outputVideo = videoTranscoding
            ? [transcode?.height?.value.map { "\($0)p" }, transcode?.videoCodec?.uppercased()].compactMap { $0 }.joined(separator: " ")
            : nil
        let sourceAudio = [media?.audioCodec?.uppercased(), media?.audioChannels?.value.map(channelLabel)].compactMap { $0 }.joined(separator: " ")
        let outputAudio = audioTranscoding
            ? [transcode?.audioCodec?.uppercased(), transcode?.audioChannels?.value.map(channelLabel)].compactMap { $0 }.joined(separator: " ")
            : nil
        let id = item.Session?.id ?? item.sessionKey ?? UUID().uuidString
        return NowPlayingSession(
            id: "\(serverID):\(id)",
            serverID: serverID,
            user: item.User?.title ?? "Unknown user",
            title: item.title ?? "Untitled",
            subtitle: subtitle?.isEmpty == true ? nil : subtitle,
            mediaType: item.type,
            state: state,
            positionSeconds: item.viewOffset?.value.map { $0 / 1000 },
            durationSeconds: item.duration?.value.map { $0 / 1000 },
            player: .init(
                name: item.Player?.title,
                product: item.Player?.product,
                platform: item.Player?.platform,
                address: item.Player?.local?.value == false ? (item.Player?.remotePublicAddress ?? item.Player?.address) : item.Player?.address,
                local: item.Player?.local?.value
            ),
            decision: decision,
            video: sourceVideo.isEmpty ? nil : .init(source: sourceVideo, output: outputVideo?.isEmpty == true ? nil : outputVideo, transcoding: videoTranscoding),
            audio: sourceAudio.isEmpty ? nil : .init(source: sourceAudio, output: outputAudio?.isEmpty == true ? nil : outputAudio, transcoding: audioTranscoding),
            container: media?.container.map {
                .init(source: $0.uppercased(), output: transcode?.container.map { $0.uppercased() }, transcoding: transcode?.container != nil && transcode?.container != $0)
            },
            bitrateKbps: item.Session?.bandwidth?.value ?? media?.bitrate?.value,
            location: item.Session?.location,
            transcodeSpeed: videoTranscoding || audioTranscoding ? transcode?.speed?.value : nil,
            hardwareTranscode: videoTranscoding ? (transcode?.transcodeHwFullPipeline?.value ?? (transcode?.transcodeHwEncoding != nil)) : nil,
            posterPath: poster.flatMap(posterPath)
        )
    }

    static func episodeCode(season: Int?, episode: Int?) -> String? {
        guard let season, let episode else { return nil }
        return "S\(season) E\(episode)"
    }

    static func resolutionLabel(_ value: String) -> String {
        switch value.lowercased() {
        case "4k": "4K"
        case "sd": "SD"
        default: value.allSatisfy(\.isNumber) ? "\(value)p" : value
        }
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

    /// Fetches an image from this server, for Stark to pass on to the browser. Only library
    /// image paths are allowed, so the token is never sent anywhere else.
    public func image(path: String, width: Int = 300, height: Int = 450) async throws -> HTTPResponseData {
        guard Self.isImagePath(path) else { throw ServerClientError.notFound }
        var components = URLComponents(url: baseURL.appending(path: "photo/:/transcode"), resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "url", value: path),
            URLQueryItem(name: "width", value: String(width)),
            URLQueryItem(name: "height", value: String(height)),
            URLQueryItem(name: "minSize", value: "1"),
        ]
        var headers = identity.headers(token: token).filter { $0.name != "Accept" }
        headers.append(("Accept", "image/jpeg,image/*"))
        let response = try await transport.send(HTTPRequestData(url: components.url!, headers: headers, timeout: .seconds(8)))
        try ServerClientError.check(response)
        return response
    }

    /// `/library/metadata/123/thumb/456` and similar. No scheme, host, `..` or query.
    public static func isImagePath(_ path: String) -> Bool {
        path.hasPrefix("/library/") && !path.contains("..") && !path.contains("?") && !path.contains("://")
            && path.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "/-_.".contains($0)) }
    }
}
