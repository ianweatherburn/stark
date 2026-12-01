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
///
/// While Plex transcodes, the item's `Media` describes the transcoder's output, not the file. The
/// file's own details come from `/library/metadata/<ratingKey>` (see `PlexSourceMedia`).
struct PlexSessionItem: Decodable {
    struct User: Decodable {
        var id: String?
        var title: String?
    }
    struct Player: Decodable {
        var title: String?
        var product: String?
        var version: String?
        var platform: String?
        var platformVersion: String?
        var state: String?
        var address: String?
        var remotePublicAddress: String?
        var local: Lenient<Bool>?
        var secure: Lenient<Bool>?
        var relayed: Lenient<Bool>?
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
        var subtitleDecision: String?
        var throttled: Lenient<Bool>?
        var speed: Lenient<Double>?
        var transcodeHwFullPipeline: Lenient<Bool>?
        var transcodeHwDecoding: String?
        var transcodeHwEncoding: String?
        var sourceVideoCodec: String?
        var sourceAudioCodec: String?
        var videoCodec: String?
        var audioCodec: String?
        var audioChannels: Lenient<Int>?
        var height: Lenient<Int>?
        var container: String?
    }
    var sessionKey: String?
    var ratingKey: String?
    var type: String?
    var title: String?
    var grandparentTitle: String?
    var grandparentRatingKey: String?
    var parentTitle: String?
    var librarySectionID: Lenient<Int>?
    var librarySectionTitle: String?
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
    var Media: [PlexMediaInfo]?
}

/// A `Media` element: one version of an item, with its parts and streams.
struct PlexMediaInfo: Decodable, Sendable {
    struct MediaPart: Decodable, Sendable {
        var decision: String?
        var Stream: [PlexStreamInfo]?
    }
    var id: Lenient<Int>?
    var videoResolution: String?
    var videoCodec: String?
    var audioCodec: String?
    var audioChannels: Lenient<Int>?
    var bitrate: Lenient<Int>?
    var container: String?
    var selected: Lenient<Bool>?
    var Part: [MediaPart]?

    var streams: [PlexStreamInfo] { Part?.flatMap { $0.Stream ?? [] } ?? [] }

    /// The selected stream of a type (1 video, 2 audio, 3 subtitle), or the first one.
    func stream(type: Int, selectedOnly: Bool = false) -> PlexStreamInfo? {
        let ofType = streams.filter { $0.streamType?.value == type }
        if let selected = ofType.first(where: { $0.selected?.value == true }) { return selected }
        return selectedOnly ? nil : ofType.first
    }
}

struct PlexStreamInfo: Decodable, Sendable {
    var streamType: Lenient<Int>?
    var codec: String?
    var language: String?
    var languageTag: String?
    var displayTitle: String?
    var selected: Lenient<Bool>?
    var decision: String?
    var channels: Lenient<Int>?
    var height: Lenient<Int>?
    var burn: String?
    /// Audio: hertz and bits per sample, such as 48000 and 24.
    var samplingRate: Lenient<Int>?
    var bitDepth: Lenient<Int>?
    /// Video: transfer characteristics (`smpte2084` is HDR10 or PQ, `arib-std-b67` is HLG) and Dolby Vision.
    var colorTrc: String?
    var DOVIPresent: Lenient<Bool>?
}

/// `GET /library/metadata/<ratingKey>`: the file as it is in the library.
struct PlexMetadataEnvelope: Decodable {
    struct Container: Decodable {
        struct Item: Decodable { var Media: [PlexMediaInfo]? }
        var Metadata: [Item]?
    }
    var MediaContainer: Container
}

/// The library's details of files being transcoded, kept per server between Now Playing checks
/// so Stark reads each file's details once per stream instead of on every check.
public actor PlexSourceCache {
    private var entries: [String: PlexMediaInfo] = [:]

    public init() {}

    func media(for key: String) -> PlexMediaInfo? { entries[key] }

    func store(_ media: PlexMediaInfo, for key: String) { entries[key] = media }

    /// Forgets files no longer being transcoded.
    func keepOnly(_ keys: Set<String>) {
        entries = entries.filter { keys.contains($0.key) }
    }

    public var count: Int { entries.count }
}

/// Reads a JSON value that Plex sometimes sends as a string or a 0/1 number.
public struct Lenient<Value: Decodable & Sendable>: Decodable, Sendable {
    public var value: Value?

    public init(_ value: Value?) {
        self.value = value
    }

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
            if Value.self == Int64.self { value = Int64(text) as? Value; return }
            if Value.self == Double.self { value = Double(text) as? Value; return }
        }
        if Value.self == Int.self, let number = try? container.decode(Double.self) { value = Int(number) as? Value; return }
        value = nil
    }
}

extension PlexMediaServerClient {
    /// What is playing now. `posterPath` builds Stark's address for a Plex image path.
    public func sessions(
        serverID: String, posterPath: (String) -> String?, sourceCache: PlexSourceCache? = nil, timeout: Duration = .seconds(6)
    ) async throws -> [NowPlayingSession] {
        let response = try await transport.send(HTTPRequestData(
            url: baseURL.appending(path: "status/sessions"),
            headers: identity.headers(token: token),
            timeout: timeout
        ))
        try ServerClientError.check(response)
        let items = try JSONDecoder().decodeBody(PlexSessionsEnvelope.self, from: response).MediaContainer.Metadata ?? []
        // Transcoded items need the file's own details. The file doesn't change during a stream,
        // so each is read from the library once and kept while the stream lasts.
        var sources: [Int: PlexMediaInfo] = [:]
        var playing: Set<String> = []
        await withTaskGroup(of: (Int, String, PlexMediaInfo?).self) { group in
            for (offset, item) in items.enumerated() where item.TranscodeSession != nil {
                guard let ratingKey = item.ratingKey else { continue }
                let mediaID = item.Media?.first?.id?.value
                let key = "\(ratingKey):\(mediaID.map(String.init) ?? "")"
                playing.insert(key)
                if let cached = await sourceCache?.media(for: key) {
                    sources[offset] = cached
                    continue
                }
                group.addTask { (offset, key, try? await self.sourceMedia(ratingKey: ratingKey, mediaID: mediaID)) }
            }
            for await (offset, key, media) in group {
                if let media {
                    sources[offset] = media
                    await sourceCache?.store(media, for: key)
                }
            }
        }
        await sourceCache?.keepOnly(playing)
        return items.enumerated().map { offset, item in
            Self.session(from: item, source: sources[offset], serverID: serverID, posterPath: posterPath)
        }
    }

    /// The library's version of the media a session plays, matched by media id.
    func sourceMedia(ratingKey: String, mediaID: Int?) async throws -> PlexMediaInfo? {
        guard ratingKey.allSatisfy(\.isNumber) else { return nil }
        let response = try await transport.send(HTTPRequestData(
            url: baseURL.appending(path: "library/metadata/\(ratingKey)"),
            headers: identity.headers(token: token),
            timeout: .seconds(4)
        ))
        try ServerClientError.check(response)
        let media = try JSONDecoder().decodeBody(PlexMetadataEnvelope.self, from: response).MediaContainer.Metadata?.first?.Media ?? []
        return media.first { $0.id?.value != nil && $0.id?.value == mediaID } ?? media.first
    }

    static func session(from item: PlexSessionItem, source: PlexMediaInfo? = nil, serverID: String, posterPath: (String) -> String?) -> NowPlayingSession {
        // What the player receives.
        let output = item.Media?.first { $0.selected?.value == true } ?? item.Media?.first
        let transcode = item.TranscodeSession
        // The file itself: the library's details while transcoding, otherwise the same media.
        let file = transcode == nil ? output : (source ?? output)
        let videoTranscoding = transcode?.videoDecision == "transcode"
        let audioTranscoding = transcode?.audioDecision == "transcode"
        let decision: NowPlayingSession.Decision = videoTranscoding ? .transcode : (transcode != nil ? .directStream : .directPlay)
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

        // While transcoding, a source detail missing from the library falls back to what the
        // transcoder reports about its input.
        let sourceVideoCodec = (source != nil || transcode == nil ? file?.videoCodec : nil) ?? transcode?.sourceVideoCodec ?? file?.videoCodec
        let sourceResolution = source != nil || transcode == nil ? file?.videoResolution : nil
        // Stream details of the file, known only from the library while transcoding.
        let fileStreamsKnown = source != nil || transcode == nil
        let sourceVideoStream = fileStreamsKnown ? file?.stream(type: 1) : nil
        let sourceAudioStream = fileStreamsKnown ? file?.stream(type: 2) : nil
        let sourceVideo = join(sourceResolution.map(resolutionLabel), sourceVideoCodec?.uppercased(), sourceVideoStream.flatMap(dynamicRange))
        let outputVideo = videoTranscoding
            ? join(output?.videoResolution.map(resolutionLabel) ?? transcode?.height?.value.map { "\($0)p" }, (transcode?.videoCodec ?? output?.videoCodec)?.uppercased())
            : nil
        let sourceAudioCodec = (source != nil || transcode == nil ? file?.audioCodec : nil) ?? transcode?.sourceAudioCodec ?? file?.audioCodec
        let sourceChannels = source != nil || transcode == nil ? file?.audioChannels?.value : nil
        let sourceAudio = join(sourceAudioCodec.map(audioCodecLabel), sourceAudioStream.flatMap(sampleLabel), sourceChannels.map(channelLabel))
        let outputAudio = audioTranscoding
            ? join((transcode?.audioCodec ?? output?.audioCodec).map(audioCodecLabel), (transcode?.audioChannels?.value ?? output?.audioChannels?.value).map(channelLabel))
            : nil
        let audioStream = output?.stream(type: 2)
        // Plex marks the subtitle in use as selected. A session that lists exactly one subtitle
        // stream is using it even when Plex leaves the mark off (some players do).
        let subtitleStream = output?.stream(type: 3, selectedOnly: true)
            ?? output.flatMap { media in
                let listed = media.streams.filter { $0.streamType?.value == 3 }
                return listed.count == 1 ? listed.first : nil
            }
        let burning = subtitleStream?.burn != nil || transcode?.subtitleDecision == "burn"
        let hardwareDecode = transcode?.transcodeHwDecoding.map { !$0.isEmpty }
        let hardwareEncode = transcode?.transcodeHwEncoding.map { !$0.isEmpty }
        let sourceContainer = file?.container
        let outputContainer = transcode?.container ?? output?.container
        let id = item.Session?.id ?? item.sessionKey ?? UUID().uuidString
        return NowPlayingSession(
            id: "\(serverID):\(id)",
            serverID: serverID,
            mediaID: item.ratingKey,
            user: item.User?.title ?? "Unknown user",
            title: item.title ?? "Untitled",
            subtitle: subtitle?.isEmpty == true ? nil : subtitle,
            mediaType: item.type,
            state: state,
            positionSeconds: item.viewOffset?.value.map { $0 / 1000 },
            durationSeconds: item.duration?.value.map { $0 / 1000 },
            player: .init(
                name: PlayFacts.decodedName(item.Player?.title),
                product: PlayFacts.decodedName(item.Player?.product),
                version: item.Player?.version,
                platform: PlayFacts.decodedName(item.Player?.platform),
                platformVersion: item.Player?.platformVersion,
                address: item.Player?.local?.value == false ? (item.Player?.remotePublicAddress ?? item.Player?.address) : item.Player?.address,
                local: item.Player?.local?.value,
                secure: item.Player?.secure?.value,
                relayed: item.Player?.relayed?.value
            ),
            decision: decision,
            video: sourceVideo.map {
                .init(source: $0, output: outputVideo, transcoding: videoTranscoding,
                      hardwareDecode: videoTranscoding ? hardwareDecode : nil, hardwareEncode: videoTranscoding ? hardwareEncode : nil)
            },
            audio: sourceAudio.map {
                .init(source: $0, output: outputAudio, transcoding: audioTranscoding, language: audioStream?.language ?? audioStream?.languageTag)
            },
            container: sourceContainer.map {
                .init(source: $0.uppercased(), output: transcode != nil ? outputContainer?.uppercased() : nil, transcoding: transcode != nil)
            },
            subtitles: subtitleStream.map {
                .init(source: join($0.codec?.uppercased()) ?? $0.displayTitle, output: burning ? "Burned in" : nil, transcoding: burning,
                      language: $0.language ?? $0.languageTag)
            },
            bitrateKbps: item.Session?.bandwidth?.value ?? output?.bitrate?.value,
            location: item.Session?.location,
            transcodeSpeed: videoTranscoding || audioTranscoding ? transcode?.speed?.value : nil,
            hardwareTranscode: videoTranscoding ? (transcode?.transcodeHwFullPipeline?.value == true || hardwareEncode == true || hardwareDecode == true) : nil,
            throttled: transcode?.throttled?.value,
            posterPath: poster.flatMap(posterPath),
            facts: PlayFacts(
                userID: item.User?.id,
                userName: item.User?.title,
                seriesID: item.type == "episode" ? item.grandparentRatingKey : nil,
                seriesTitle: item.type == "episode" ? item.grandparentTitle : nil,
                season: item.type == "episode" ? item.parentIndex?.value : nil,
                episode: item.type == "episode" ? item.index?.value : nil,
                year: item.year?.value,
                libraryID: item.librarySectionID?.value.map(String.init),
                libraryName: item.librarySectionTitle,
                sourceResolution: PlayFacts.normalizedResolution(sourceResolution ?? sourceVideoStream?.height?.value.map(String.init)),
                outputResolution: videoTranscoding
                    ? PlayFacts.normalizedResolution(output?.videoResolution ?? transcode?.height?.value.map(String.init))
                    : PlayFacts.normalizedResolution(sourceResolution),
                transcodeReasons: Self.transcodeReasons(
                    videoTranscoding: videoTranscoding, audioTranscoding: audioTranscoding,
                    sourceVideoCodec: sourceVideoCodec, outputVideoCodec: transcode?.videoCodec,
                    sourceAudioCodec: sourceAudioCodec, outputAudioCodec: transcode?.audioCodec,
                    containerChanged: transcode != nil && outputContainer != nil && sourceContainer != nil && outputContainer != sourceContainer,
                    burningSubtitles: burning
                ),
                posterImage: poster
            )
        )
    }

    /// Why Plex isn't sending the file as it is, worked out from what it converts. Plex's
    /// sessions don't say why, so this is what changed rather than the player's reason.
    static func transcodeReasons(
        videoTranscoding: Bool, audioTranscoding: Bool, sourceVideoCodec: String?, outputVideoCodec: String?,
        sourceAudioCodec: String?, outputAudioCodec: String?, containerChanged: Bool, burningSubtitles: Bool
    ) -> [String]? {
        var reasons: [String] = []
        if burningSubtitles { reasons.append("Subtitles burned in") }
        if videoTranscoding {
            if let from = sourceVideoCodec?.lowercased(), let to = outputVideoCodec?.lowercased(), from != to {
                reasons.append("Video codec \(from.uppercased()) not supported")
            } else if !burningSubtitles {
                reasons.append("Bitrate or resolution limit")
            }
        }
        if audioTranscoding {
            if let from = sourceAudioCodec { reasons.append("Audio codec \(audioCodecLabel(from)) not supported") } else { reasons.append("Audio") }
        }
        if !videoTranscoding, !audioTranscoding, containerChanged { reasons.append("Container") }
        return reasons.isEmpty ? nil : reasons
    }

    /// Joins the non-empty parts with spaces, or nil when there are none.
    /// Plex's codec ids as people know them: `dca` is DTS.
    static func audioCodecLabel(_ codec: String) -> String {
        switch codec.lowercased() {
        case "dca": "DTS"
        case "dca-ma": "DTS-HD MA"
        case "truehd": "TrueHD"
        default: codec.uppercased()
        }
    }

    static func dynamicRange(_ stream: PlexStreamInfo) -> String? {
        dynamicRange(colorTrc: stream.colorTrc, dolbyVision: stream.DOVIPresent?.value)
    }

    static func sampleLabel(_ stream: PlexStreamInfo) -> String? {
        MediaFormat.sample(rate: stream.samplingRate?.value, bitDepth: stream.bitDepth?.value)
    }

    static func join(_ parts: String?...) -> String? {
        let joined = parts.compactMap { $0?.isEmpty == false ? $0 : nil }.joined(separator: " ")
        return joined.isEmpty ? nil : joined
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
        if path.hasPrefix("/library/") {
            return !path.contains("..") && !path.contains("?") && !path.contains("://")
                && path.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "/-_.".contains($0)) }
        }
        // Cast photos are on Plex's own image hosts; Plex's transcoder fetches them, not the browser.
        guard let url = URL(string: path), url.scheme == "https", let host = url.host(), allowedImageHosts.contains(host),
              url.query == nil, url.user == nil, url.port == nil, !path.contains("..")
        else { return false }
        return path.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || ":/-_.".contains($0)) }
    }

    static let allowedImageHosts: Set<String> = ["metadata-static.plex.tv", "image.tmdb.org", "artworks.thetvdb.com"]
}
