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
        public var platform: String?
        public var address: String?
        /// True when the player is on the server's network.
        public var local: Bool?

        public init(name: String? = nil, product: String? = nil, platform: String? = nil, address: String? = nil, local: Bool? = nil) {
            self.name = name
            self.product = product
            self.platform = platform
            self.address = address
            self.local = local
        }
    }

    /// Source and output for one kind of stream, such as "1080p HEVC" to "720p H.264".
    public struct Track: Codable, Sendable, Hashable {
        public var source: String?
        public var output: String?
        public var transcoding: Bool

        public init(source: String? = nil, output: String? = nil, transcoding: Bool = false) {
            self.source = source
            self.output = output
            self.transcoding = transcoding
        }
    }

    /// Unique across servers: `<server id>:<server's session id>`.
    public var id: String
    public var serverID: String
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
    /// What the stream uses, in kilobits per second.
    public var bitrateKbps: Int?
    /// Where the viewer is, from the server's point of view.
    public var location: String?
    /// Transcoder speed relative to real time, when transcoding.
    public var transcodeSpeed: Double?
    public var hardwareTranscode: Bool?
    /// Stark's own address for the poster, so the browser never talks to the media server.
    public var posterPath: String?
    public var startedAt: Date?

    public init(
        id: String, serverID: String, user: String, title: String, subtitle: String? = nil, mediaType: String? = nil,
        state: State, positionSeconds: Double? = nil, durationSeconds: Double? = nil, player: Player = Player(),
        decision: Decision = .unknown, video: Track? = nil, audio: Track? = nil, container: Track? = nil,
        bitrateKbps: Int? = nil, location: String? = nil, transcodeSpeed: Double? = nil, hardwareTranscode: Bool? = nil,
        posterPath: String? = nil, startedAt: Date? = nil
    ) {
        self.id = id
        self.serverID = serverID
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
        self.bitrateKbps = bitrateKbps
        self.location = location
        self.transcodeSpeed = transcodeSpeed
        self.hardwareTranscode = hardwareTranscode
        self.posterPath = posterPath
        self.startedAt = startedAt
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
