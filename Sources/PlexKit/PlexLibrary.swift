import Foundation
import StarkCore

/// `GET /library/metadata/<ratingKey>`, with the fields Media Details shows.
struct PlexItemEnvelope: Decodable {
    struct Container: Decodable { var Metadata: [PlexLibraryItem]? }
    var MediaContainer: Container
}

struct PlexTag: Decodable {
    var id: Lenient<Int>?
    var tag: String?
    var role: String?
    var thumb: String?
}

struct PlexLibraryItem: Decodable {
    struct Media: Decodable {
        struct Part: Decodable {
            var file: String?
            var size: Lenient<Int64>?
            var container: String?
            var Stream: [PlexLibraryStream]?
        }
        var bitrate: Lenient<Int>?
        var width: Lenient<Int>?
        var height: Lenient<Int>?
        var aspectRatio: Lenient<Double>?
        var videoResolution: String?
        var videoCodec: String?
        var container: String?
        var Part: [Part]?
    }
    var ratingKey: String?
    var type: String?
    var title: String?
    var titleSort: String?
    var childCount: Lenient<Int>?
    var leafCount: Lenient<Int>?
    var grandparentTitle: String?
    var grandparentRatingKey: String?
    var parentRatingKey: String?
    var parentTitle: String?
    var parentIndex: Lenient<Int>?
    var index: Lenient<Int>?
    var summary: String?
    var tagline: String?
    var thumb: String?
    var parentThumb: String?
    var grandparentThumb: String?
    var librarySectionTitle: String?
    var art: String?
    var grandparentArt: String?
    var duration: Lenient<Double>?
    var originallyAvailableAt: String?
    var addedAt: Lenient<Int>?
    var year: Lenient<Int>?
    var contentRating: String?
    var studio: String?
    /// The token owner's rating, 0 to 10.
    var userRating: Lenient<Double>?
    /// The audience rating, 0 to 10 (Rotten Tomatoes audience, IMDb or TMDB, as the library's agent sets it).
    var audienceRating: Lenient<Double>?
    var grandparentGuid: String?
    var lastRatedAt: Lenient<Int>?
    struct GuidTag: Decodable { var id: String? }
    var guid: String?
    var Guid: [GuidTag]?
    var Genre: [PlexTag]?
    var Director: [PlexTag]?
    var Writer: [PlexTag]?
    var Role: [PlexTag]?
    var Media: [Media]?
}

struct PlexLibraryStream: Decodable {
    var streamType: Lenient<Int>?
    var codec: String?
    var bitrate: Lenient<Int>?
    var frameRate: Lenient<Double>?
    var bitDepth: Lenient<Int>?
    var chromaSubsampling: String?
    var samplingRate: Lenient<Int>?
    var channels: Lenient<Int>?
    var language: String?
    var languageTag: String?
    var title: String?
    var displayTitle: String?
    var forced: Lenient<Bool>?
    var colorTrc: String?
    var DOVIPresent: Lenient<Bool>?
}

/// `GET /library/sections`.
struct PlexSectionsEnvelope: Decodable {
    struct Container: Decodable {
        struct Directory: Decodable {
            var key: String?
            var type: String?
            var title: String?
            var createdAt: Lenient<Double>?
        }
        var Directory: [Directory]?
    }
    var MediaContainer: Container
}

extension PlexMediaServerClient {
    /// Media Details for a library item. For an episode, the cast is the show's, followed by the
    /// episode's guest stars.
    public func mediaDetails(ratingKey: String, posterPath: (String) -> String?) async throws -> MediaDetails {
        let item = try await libraryItem(ratingKey: ratingKey)
        var roles = item.Role ?? []
        var ids = Self.externalIDs(item)
        var showRating: Int?
        if item.type == "episode", let show = item.grandparentRatingKey, let showItem = try? await libraryItem(ratingKey: show) {
            showRating = PlexRatings.stars(showItem.userRating?.value)
            let showRoles = showItem.Role ?? []
            let known = Set(showRoles.compactMap { $0.id?.value })
            roles = showRoles + roles.filter { $0.id?.value.map { !known.contains($0) } ?? true }
            ids = Self.externalIDs(showItem)
        }
        var details = Self.details(from: item, roles: roles, posterPath: posterPath)
        details.externalIDs = ids.isEmpty ? nil : ids
        details.parents = Self.ratingParents(item)
        if let index = details.parents?.firstIndex(where: { $0.kind == "show" }) {
            details.parents?[index].userRating = showRating
        }
        return details
    }

    /// An episode's season and show, from what the episode itself says. Nothing else is asked.
    static func ratingParents(_ item: PlexLibraryItem) -> [RatingParent]? {
        guard item.type == "episode" else { return nil }
        var parents: [RatingParent] = []
        let show = item.grandparentTitle
        if let season = item.parentRatingKey, isRatingKey(season) {
            let number = item.parentIndex?.value
            parents.append(RatingParent(id: season, kind: "season", title: item.parentTitle ?? number.map { "Season \($0)" } ?? "Season",
                                        showTitle: show, season: number))
        }
        if let key = item.grandparentRatingKey, isRatingKey(key) {
            parents.append(RatingParent(id: key, kind: "show", title: show ?? "Show"))
        }
        return parents.isEmpty ? nil : parents
    }

    /// The season and show above an episode, for rating them. One read of the episode.
    public func ratingParents(ratingKey: String) async throws -> [RatingParent] {
        guard Self.isRatingKey(ratingKey) else { throw ServerClientError.notFound }
        return Self.ratingParents(try await libraryItem(ratingKey: ratingKey)) ?? []
    }

    /// The movies and shows in this server's libraries that an actor appears in.
    public func credits(personID: String, name: String, photoPath: String?, posterPath: (String) -> String?) async throws -> PersonCredits {
        guard personID.allSatisfy(\.isNumber) else { throw ServerClientError.notFound }
        let sectionsResponse = try await transport.send(HTTPRequestData(
            url: baseURL.appending(path: "library/sections"), headers: identity.headers(token: token), timeout: .seconds(6)
        ))
        try ServerClientError.check(sectionsResponse)
        let sections = (try JSONDecoder().decodeBody(PlexSectionsEnvelope.self, from: sectionsResponse).MediaContainer.Directory ?? [])
            .filter { $0.type == "movie" || $0.type == "show" }
            .compactMap(\.key)
            .filter { $0.allSatisfy(\.isNumber) }
        var found: [PlexLibraryItem] = []
        try await withThrowingTaskGroup(of: [PlexLibraryItem].self) { group in
            for section in sections {
                group.addTask {
                    var components = URLComponents(url: baseURL.appending(path: "library/sections/\(section)/all"), resolvingAgainstBaseURL: false)!
                    components.queryItems = [URLQueryItem(name: "actor", value: personID)]
                    let response = try await transport.send(HTTPRequestData(url: components.url!, headers: identity.headers(token: token), timeout: .seconds(8)))
                    try ServerClientError.check(response)
                    return try JSONDecoder().decodeBody(PlexItemEnvelope.self, from: response).MediaContainer.Metadata ?? []
                }
            }
            for try await items in group { found += items }
        }
        let items = found
            .sorted { ($0.year?.value ?? 0, $0.title ?? "") > ($1.year?.value ?? 0, $1.title ?? "") }
            .compactMap { item -> PersonCredits.Item? in
                guard let key = item.ratingKey else { return nil }
                return .init(id: key, title: item.title ?? "Untitled", mediaType: item.type, year: item.year?.value, posterPath: item.thumb.flatMap(posterPath))
            }
        return PersonCredits(id: personID, name: name, photoPath: photoPath, items: items)
    }

    /// Stops a stream. Plex only allows this with Plex Pass; the player shows `reason`.
    public func stopSession(id: String, reason: String) async throws {
        var components = URLComponents(url: baseURL.appending(path: "status/sessions/terminate"), resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "sessionId", value: id), URLQueryItem(name: "reason", value: reason)]
        let response = try await transport.send(HTTPRequestData(url: components.url!, headers: identity.headers(token: token), timeout: .seconds(8)))
        try ServerClientError.check(response)
    }

    func libraryItem(ratingKey: String) async throws -> PlexLibraryItem {
        guard !ratingKey.isEmpty, ratingKey.allSatisfy(\.isNumber) else { throw ServerClientError.notFound }
        var components = URLComponents(url: baseURL.appending(path: "library/metadata/\(ratingKey)"), resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "includeGuids", value: "1")]
        let response = try await transport.send(HTTPRequestData(url: components.url!, headers: identity.headers(token: token), timeout: .seconds(6)))
        try ServerClientError.check(response)
        guard let item = try JSONDecoder().decodeBody(PlexItemEnvelope.self, from: response).MediaContainer.Metadata?.first else {
            throw ServerClientError.notFound
        }
        return item
    }

    static func externalIDs(_ item: PlexLibraryItem) -> MediaDetails.ExternalIDs {
        let guids = (item.Guid ?? []).compactMap(\.id) + (item.guid.map { [$0] } ?? [])
        return .plex(guids: guids, show: item.type == "show" || item.type == "season" || item.type == "episode")
    }

    static func details(from item: PlexLibraryItem, roles: [PlexTag], posterPath: (String) -> String?) -> MediaDetails {
        let isEpisode = item.type == "episode"
        let episodeCode: String? = {
            guard let season = item.parentIndex?.value, let episode = item.index?.value else { return nil }
            return "S\(season) · E\(episode)"
        }()
        let subtitle: String? = isEpisode ? [episodeCode, item.title].compactMap { $0 }.joined(separator: " – ") : nil
        let poster = (isEpisode ? item.grandparentThumb ?? item.parentThumb : nil) ?? item.thumb
        let files = (item.Media ?? []).map { media in
            let part = media.Part?.first
            let streams = media.Part?.flatMap { $0.Stream ?? [] } ?? []
            let video = streams.first { $0.streamType?.value == 1 }
            let path = part?.file.map(MediaFormat.split(path:))
            let resolution = media.width?.value.flatMap { width in
                media.height?.value.map { MediaFormat.list("\(width)x\($0)", media.aspectRatio?.value.map { String(format: "%.2f", $0) }) ?? "" }
            }
            let videoLine = video.map { stream in
                MediaFormat.list(
                    media.videoResolution.map(resolutionLabel),
                    (stream.codec ?? media.videoCodec)?.uppercased(),
                    stream.bitrate?.value.map { "\($0) kbps" },
                    stream.frameRate?.value.map { String(format: "%g fps", ($0 * 1000).rounded() / 1000) },
                    stream.bitDepth?.value.map { "\($0) bit" },
                    stream.chromaSubsampling,
                    dynamicRange(colorTrc: stream.colorTrc, dolbyVision: stream.DOVIPresent?.value)
                )
            } ?? nil
            let audio = streams.filter { $0.streamType?.value == 2 }.compactMap { stream in
                MediaFormat.list(
                    stream.language ?? stream.languageTag,
                    [stream.codec.map(audioCodecLabel), stream.channels?.value.map(MediaFormat.channels)].compactMap { $0 }.joined(separator: " "),
                    MediaFormat.sample(rate: stream.samplingRate?.value, bitDepth: stream.bitDepth?.value),
                    stream.bitrate?.value.map { "\($0) kbps" }
                )
            }
            let subtitles = streams.filter { $0.streamType?.value == 3 }.compactMap { stream in
                MediaFormat.list(
                    [stream.language ?? stream.languageTag ?? "Unknown", stream.forced?.value == true ? "Forced" : nil, stream.title]
                        .compactMap { $0 }.joined(separator: " "),
                    stream.codec?.uppercased()
                )
            }
            return MediaDetails.File(
                name: path?.name, folder: path?.folder, sizeBytes: part?.size?.value, bitrateKbps: media.bitrate?.value,
                container: (part?.container ?? media.container)?.uppercased(), resolution: resolution, video: videoLine,
                audio: audio, subtitles: subtitles
            )
        }
        var details = MediaDetails(
            id: item.ratingKey ?? "",
            title: (isEpisode ? item.grandparentTitle : nil) ?? item.title ?? "Untitled",
            subtitle: subtitle?.isEmpty == true ? nil : subtitle,
            mediaType: item.type,
            summary: item.summary?.isEmpty == false ? item.summary : nil,
            tagline: item.tagline,
            posterPath: poster.flatMap(posterPath),
            durationSeconds: item.duration?.value.map { $0 / 1000 },
            released: item.originallyAvailableAt,
            added: item.addedAt?.value.map { Date(timeIntervalSince1970: TimeInterval($0)) },
            year: item.year?.value,
            contentRating: item.contentRating,
            genres: (item.Genre ?? []).compactMap(\.tag),
            studios: item.studio.map { [$0] } ?? [],
            directors: (item.Director ?? []).compactMap(\.tag),
            writers: (item.Writer ?? []).compactMap(\.tag),
            cast: roles.compactMap { role in
                guard let id = role.id?.value, let name = role.tag else { return nil }
                return .init(id: String(id), name: name, character: role.role, photoPath: role.thumb.flatMap(posterPath))
            },
            files: files
        )
        details.userRating = PlexRatings.stars(item.userRating?.value)
        return details
    }

    static func dynamicRange(colorTrc: String?, dolbyVision: Bool?) -> String? {
        if dolbyVision == true { return "Dolby Vision" }
        switch colorTrc?.lowercased() {
        case "smpte2084": return "HDR10"
        case "arib-std-b67": return "HLG"
        default: return nil
        }
    }
}
