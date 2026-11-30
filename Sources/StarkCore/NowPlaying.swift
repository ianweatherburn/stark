import Foundation
import Observation

/// One stream playing on a server, in the same shape for Plex and Silo.
public struct NowPlayingSession: Codable, Sendable, Hashable, Identifiable {
    public enum State: String, Codable, Sendable {
        case playing, paused, buffering
    }

    /// How the server delivers the file.
    public enum Decision: String, Codable, Sendable {
        /// The file as it is.
        case directPlay
        /// Repackaged or with only the audio converted; the video is copied.
        case directStream
        /// Video converted.
        case transcode
        case unknown
    }

    public struct Player: Codable, Sendable, Hashable {
        public var name: String?
        public var product: String?
        /// The app's version, such as "2026.23.1".
        public var version: String?
        public var platform: String?
        /// The device's OS version, such as "14".
        public var platformVersion: String?
        public var address: String?
        /// True when the player is on the server's network.
        public var local: Bool?
        /// True when the connection is encrypted.
        public var secure: Bool?
        /// True when the stream goes through Plex's relay.
        public var relayed: Bool?

        public init(
            name: String? = nil, product: String? = nil, version: String? = nil, platform: String? = nil,
            platformVersion: String? = nil, address: String? = nil, local: Bool? = nil, secure: Bool? = nil, relayed: Bool? = nil
        ) {
            self.name = name
            self.product = product
            self.version = version
            self.platform = platform
            self.platformVersion = platformVersion
            self.address = address
            self.local = local
            self.secure = secure
            self.relayed = relayed
        }
    }

    /// Source and output for one kind of stream, such as "1080p HEVC" to "720p H.264".
    public struct Track: Codable, Sendable, Hashable {
        public var source: String?
        public var output: String?
        public var transcoding: Bool
        /// Language of this stream, for audio and subtitles.
        public var language: String?
        /// Hardware decoding of the source and hardware encoding of the output, when transcoding.
        public var hardwareDecode: Bool?
        public var hardwareEncode: Bool?

        public init(
            source: String? = nil, output: String? = nil, transcoding: Bool = false, language: String? = nil,
            hardwareDecode: Bool? = nil, hardwareEncode: Bool? = nil
        ) {
            self.source = source
            self.output = output
            self.transcoding = transcoding
            self.language = language
            self.hardwareDecode = hardwareDecode
            self.hardwareEncode = hardwareEncode
        }
    }

    /// Unique across servers: `<server id>:<server's session id>`.
    public var id: String
    public var serverID: String
    /// The server's id for what is playing (Plex rating key, Silo content id), for Media Details.
    public var mediaID: String?
    public var user: String
    /// Title of the episode, movie or track.
    public var title: String
    /// Show and episode number, artist, or year.
    public var subtitle: String?
    public var mediaType: String?
    public var state: State
    public var positionSeconds: Double?
    public var durationSeconds: Double?
    public var player: Player
    public var decision: Decision
    public var video: Track?
    public var audio: Track?
    public var container: Track?
    /// The subtitle shown, and whether it is burned into the video.
    public var subtitles: Track?
    /// What the stream uses, in kilobits per second.
    public var bitrateKbps: Int?
    /// Where the viewer is, from the server's point of view.
    public var location: String?
    /// Transcoder speed relative to real time, when transcoding.
    public var transcodeSpeed: Double?
    public var hardwareTranscode: Bool?
    /// True when the transcoder is ahead and waiting, which is normal and good.
    public var throttled: Bool?
    /// Stark's own address for the poster, so the browser never talks to the media server.
    public var posterPath: String?
    public var startedAt: Date?
    /// What watch statistics record about the play and never show on Now Playing.
    public var facts: PlayFacts?

    public init(
        id: String, serverID: String, mediaID: String? = nil, user: String, title: String, subtitle: String? = nil, mediaType: String? = nil,
        state: State, positionSeconds: Double? = nil, durationSeconds: Double? = nil, player: Player = Player(),
        decision: Decision = .unknown, video: Track? = nil, audio: Track? = nil, container: Track? = nil,
        subtitles: Track? = nil, bitrateKbps: Int? = nil, location: String? = nil, transcodeSpeed: Double? = nil,
        hardwareTranscode: Bool? = nil, throttled: Bool? = nil, posterPath: String? = nil, startedAt: Date? = nil,
        facts: PlayFacts? = nil
    ) {
        self.id = id
        self.serverID = serverID
        self.mediaID = mediaID
        self.user = user
        self.title = title
        self.subtitle = subtitle
        self.mediaType = mediaType
        self.state = state
        self.positionSeconds = positionSeconds
        self.durationSeconds = durationSeconds
        self.player = player
        self.decision = decision
        self.video = video
        self.audio = audio
        self.container = container
        self.subtitles = subtitles
        self.bitrateKbps = bitrateKbps
        self.location = location
        self.transcodeSpeed = transcodeSpeed
        self.hardwareTranscode = hardwareTranscode
        self.throttled = throttled
        self.posterPath = posterPath
        self.startedAt = startedAt
        self.facts = facts
    }
}

/// Details of a play kept for watch statistics: who, from which library, and why it transcoded.
public struct PlayFacts: Codable, Sendable, Hashable {
    /// The server's id for the account (Plex account id, Silo user id).
    public var userID: String?
    /// The account's name on its own, without a Silo profile.
    public var userName: String?
    public var profileName: String?
    /// The show (Plex grandparent rating key; Silo gives only its title).
    public var seriesID: String?
    public var seriesTitle: String?
    public var season: Int?
    public var episode: Int?
    public var year: Int?
    public var libraryID: String?
    public var libraryName: String?
    /// The file's resolution and the resolution sent, such as "4K" and "1080p".
    public var sourceResolution: String?
    public var outputResolution: String?
    /// Why the server isn't sending the file as it is, in words.
    public var transcodeReasons: [String]?
    /// The server's image path for the poster that stays valid (Plex), for watch statistics.
    public var posterImage: String?

    public init(
        userID: String? = nil, userName: String? = nil, profileName: String? = nil, seriesID: String? = nil, seriesTitle: String? = nil,
        season: Int? = nil, episode: Int? = nil, year: Int? = nil, libraryID: String? = nil, libraryName: String? = nil,
        sourceResolution: String? = nil, outputResolution: String? = nil, transcodeReasons: [String]? = nil, posterImage: String? = nil
    ) {
        self.userID = userID
        self.userName = userName
        self.profileName = profileName
        self.seriesID = seriesID
        self.seriesTitle = seriesTitle
        self.season = season
        self.episode = episode
        self.year = year
        self.libraryID = libraryID
        self.libraryName = libraryName
        self.sourceResolution = sourceResolution
        self.outputResolution = outputResolution
        self.transcodeReasons = transcodeReasons
        self.posterImage = posterImage
    }

    /// A device or app name as people write it: some players send theirs URL-encoded, such as
    /// "Plezy%20tvOS".
    public static func decodedName(_ value: String?) -> String? {
        guard let value else { return nil }
        guard value.contains("%"), let decoded = value.removingPercentEncoding else { return value }
        return decoded.trimmingCharacters(in: .whitespaces)
    }

    /// "4K", "1080p", "720p", "SD" from a height in pixels.
    public static func resolution(height: Int) -> String {
        switch height {
        case 1600...: "4K"
        case 900...: "1080p"
        case 650...: "720p"
        case 500...: "576p"
        case 400...: "480p"
        default: "SD"
        }
    }

    /// Plain resolution labels from the many ways servers write them.
    public static func normalizedResolution(_ value: String?) -> String? {
        guard let raw = value?.trimmingCharacters(in: .whitespaces).lowercased(), !raw.isEmpty else { return nil }
        if raw == "4k" || raw == "2160" || raw == "2160p" || raw == "uhd" { return "4K" }
        if raw == "sd" { return "SD" }
        let digits = raw.prefix { $0.isNumber }
        if let height = Int(digits), height > 0 {
            // "1920x1080" style: the height is after the x.
            if raw.contains("x"), let last = raw.split(separator: "x").last, let h = Int(last.prefix { $0.isNumber }) { return resolution(height: h) }
            return resolution(height: height)
        }
        return value
    }
}

/// What is playing on one server, or why Stark can't tell.
public struct ServerActivity: Codable, Sendable, Hashable, Identifiable {
    public var id: String { serverID }
    public var serverID: String
    public var sessions: [NowPlayingSession]
    public var checkedAt: Date?
    /// Set when the last check failed; `sessions` then holds the last known list.
    public var problem: String?

    public init(serverID: String, sessions: [NowPlayingSession] = [], checkedAt: Date? = nil, problem: String? = nil) {
        self.serverID = serverID
        self.sessions = sessions
        self.checkedAt = checkedAt
        self.problem = problem
    }
}

/// Now Playing for every server, as one observable model. Like `StatusBoard`, the server streams
/// its changes to the browser, and a future SwiftUI app can bind to it directly.
@MainActor
@Observable
public final class ActivityBoard {
    public private(set) var activity: [String: ServerActivity] = [:]

    public init() {}

    public func update(_ value: ServerActivity) {
        // Only the check time changed: don't wake every observer each poll.
        if var existing = activity[value.serverID] {
            existing.checkedAt = value.checkedAt
            if existing == value { return }
        }
        activity[value.serverID] = value
    }

    public func remove(serverID: String) {
        activity[serverID] = nil
    }

    public var snapshot: [ServerActivity] {
        activity.values.sorted { $0.serverID < $1.serverID }
    }

    public func updates() -> Observations<[ServerActivity], Never> {
        Observations { self.snapshot }
    }
}
