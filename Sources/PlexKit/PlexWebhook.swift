import Foundation

/// The events a Plex Media Server sends to webhook URLs. Webhooks need Plex Pass on the server
/// owner's account. See https://support.plex.tv/articles/115002267687-webhooks/.
public enum PlexWebhookEvent: String, Codable, Sendable, CaseIterable {
    case libraryOnDeck = "library.on.deck"
    case libraryNew = "library.new"
    case mediaPause = "media.pause"
    case mediaPlay = "media.play"
    case mediaRate = "media.rate"
    case mediaResume = "media.resume"
    case mediaScrobble = "media.scrobble"
    case mediaStop = "media.stop"
    case databaseBackup = "admin.database.backup"
    case databaseCorrupted = "admin.database.corrupted"
    case deviceNew = "device.new"
    case playbackStarted = "playback.started"

    /// Playback events. Stark records these but doesn't alert on them: stream alerts come from the
    /// server's live connection, so webhooks would send each alert twice.
    public var isPlayback: Bool {
        switch self {
        case .mediaPlay, .mediaPause, .mediaResume, .mediaStop, .playbackStarted: true
        default: false
        }
    }
}

/// An id Plex sends as a number in some payloads and a string in others.
public struct LooseID: Decodable, Sendable, Hashable {
    public var value: String

    public init(_ value: String) {
        self.value = value
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let number = try? container.decode(Int.self) {
            value = String(number)
        } else {
            value = try container.decode(String.self)
        }
    }
}

/// The JSON part of a Plex webhook. Every field is optional: Plex leaves out what doesn't apply
/// and has changed the payload between releases.
public struct PlexWebhookPayload: Decodable, Sendable, Hashable {
    public struct Account: Decodable, Sendable, Hashable {
        public var id: Int?
        public var title: String?
    }

    public struct Server: Decodable, Sendable, Hashable {
        public var title: String?
        public var uuid: String?
    }

    public struct Player: Decodable, Sendable, Hashable {
        public var title: String?
        public var uuid: String?
        public var publicAddress: String?
        public var local: Bool?
    }

    public struct Metadata: Decodable, Sendable, Hashable {
        public var ratingKey: String?
        /// The season's key, for an episode; the show's, for a season.
        public var parentRatingKey: String?
        /// The show's key, for an episode.
        public var grandparentRatingKey: String?
        public var librarySectionID: LooseID?
        public var type: String?
        public var title: String?
        public var parentTitle: String?
        public var grandparentTitle: String?
        public var index: Int?
        public var parentIndex: Int?
        public var year: Int?
        public var librarySectionTitle: String?
        public var userRating: Double?
        public var thumb: String?
        public var parentThumb: String?
        public var grandparentThumb: String?

        /// The poster to show: the show's for an episode, the season's or item's otherwise.
        public var posterImage: String? {
            type == "episode" ? (grandparentThumb ?? parentThumb ?? thumb) : (thumb ?? parentThumb ?? grandparentThumb)
        }
    }

    /// The raw event name, kept even when Stark doesn't know it.
    public var event: String
    public var user: Bool?
    public var owner: Bool?
    public var account: Account?
    public var server: Server?
    public var player: Player?
    public var metadata: Metadata?
    /// The rating for `media.rate`, when Plex includes it (0 to 10).
    public var rating: Double?

    enum CodingKeys: String, CodingKey {
        case event, user, owner, rating
        case account = "Account"
        case server = "Server"
        case player = "Player"
        case metadata = "Metadata"
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        event = try container.decode(String.self, forKey: .event)
        user = try? container.decodeIfPresent(Bool.self, forKey: .user)
        owner = try? container.decodeIfPresent(Bool.self, forKey: .owner)
        account = try? container.decodeIfPresent(Account.self, forKey: .account)
        server = try? container.decodeIfPresent(Server.self, forKey: .server)
        player = try? container.decodeIfPresent(Player.self, forKey: .player)
        metadata = try? container.decodeIfPresent(Metadata.self, forKey: .metadata)
        rating = Self.lenientDouble(container, .rating)
    }

    static func lenientDouble(_ container: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> Double? {
        if let value = try? container.decodeIfPresent(Double.self, forKey: key) { return value }
        if let text = try? container.decodeIfPresent(String.self, forKey: key) { return Double(text) }
        return nil
    }

    public var knownEvent: PlexWebhookEvent? { PlexWebhookEvent(rawValue: event) }
}

extension PlexWebhookPayload.Metadata {
    /// A readable name: "Show · S1E2 · Episode", "Album by Artist", or "Movie (2024)".
    public var displayTitle: String {
        let title = self.title ?? "Untitled"
        switch type {
        case "episode":
            var parts: [String] = []
            if let show = grandparentTitle { parts.append(show) }
            if let season = parentIndex, let episode = index { parts.append("S\(season)E\(episode)") }
            parts.append(title)
            return parts.joined(separator: " · ")
        case "track":
            if let artist = grandparentTitle { return "\(title) by \(artist)" }
            return title
        case "season":
            if let show = parentTitle { return "\(show) · \(title)" }
            return title
        case "album":
            if let artist = parentTitle { return "\(title) by \(artist)" }
            return title
        default:
            if let year { return "\(title) (\(year))" }
            return title
        }
    }
}

public enum PlexWebhookError: Error, CustomStringConvertible, Equatable {
    case notMultipart
    case missingPayload
    case invalidPayload(String)

    public var description: String {
        switch self {
        case .notMultipart: "The request is not multipart/form-data."
        case .missingPayload: "The request has no payload part."
        case .invalidPayload(let detail): "The payload is not valid Plex webhook JSON: \(detail)"
        }
    }
}

/// Reads a Plex webhook request: a multipart/form-data POST whose `payload` part holds the JSON.
/// Some events add a `thumb` part with a JPEG poster, which Stark ignores.
public enum PlexWebhookParser {
    public static func parse(body: Data, contentType: String) throws -> PlexWebhookPayload {
        let json = try payloadPart(body: body, contentType: contentType)
        do {
            return try JSONDecoder().decode(PlexWebhookPayload.self, from: json)
        } catch {
            throw PlexWebhookError.invalidPayload(String(describing: error).prefix(200).description)
        }
    }

    /// The bytes of the `payload` form field.
    static func payloadPart(body: Data, contentType: String) throws -> Data {
        guard let boundary = boundary(from: contentType) else { throw PlexWebhookError.notMultipart }
        let delimiter = Data("--\(boundary)".utf8)
        let headerEnd = Data("\r\n\r\n".utf8)
        var searchStart = body.startIndex
        var partStarts: [Data.Index] = []
        while let range = body.range(of: delimiter, in: searchStart..<body.endIndex) {
            partStarts.append(range.upperBound)
            searchStart = range.upperBound
        }
        for (offset, start) in partStarts.enumerated() {
            let end = offset + 1 < partStarts.count ? partStarts[offset + 1] - delimiter.count : body.endIndex
            guard start < end else { continue }
            let part = body[start..<end]
            guard let split = part.range(of: headerEnd) else { continue }
            let headers = String(decoding: part[part.startIndex..<split.lowerBound], as: UTF8.self).lowercased()
            guard headers.contains("name=\"payload\"") else { continue }
            var content = part[split.upperBound..<part.endIndex]
            // Each part ends with CRLF before the next delimiter.
            if content.suffix(2) == Data("\r\n".utf8) { content = content.dropLast(2) }
            return Data(content)
        }
        throw PlexWebhookError.missingPayload
    }

    static func boundary(from contentType: String) -> String? {
        let parts = contentType.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.first?.lowercased() == "multipart/form-data" else { return nil }
        for parameter in parts.dropFirst() {
            let pair = parameter.split(separator: "=", maxSplits: 1).map(String.init)
            guard pair.count == 2, pair[0].lowercased() == "boundary" else { continue }
            var value = pair[1]
            if value.hasPrefix("\""), value.hasSuffix("\""), value.count >= 2 { value = String(value.dropFirst().dropLast()) }
            return value.isEmpty ? nil : value
        }
        return nil
    }
}
