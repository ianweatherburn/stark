import Foundation
import StarkCore

/// `GET /api/v2/catalog/items/{content id}`: the fields of `CatalogItemDetail` that Media Details shows.
struct SiloItemDetail: Decodable {
    /// The acting profile's rating, 1 to 10.
    var user_rating: Int?
    struct Cast: Decodable {
        var person_id: String?
        var name: String?
        var character: String?
        var photo_url: String?
        var order: Int?
    }
    struct Crew: Decodable {
        var name: String?
        var job: String?
    }
    struct Version: Decodable {
        struct Video: Decodable {
            var codec: String?
            var width: Int?
            var height: Int?
            var aspect_ratio: String?
            var bitrate: Int?
            var frame_rate: String?
            var bit_depth: Int?
            var pixel_format: String?
            var video_range_type: String?
            /// Silo sends a string (such as a Dolby Vision profile); older builds sent true or false.
            var dolby_vision: SiloFlag?
        }
        struct Audio: Decodable {
            var codec: String?
            var channels: Int?
            var language: String?
            var bitrate: Int?
            var sample_rate: Int?
            var bit_depth: Int?
            var title: String?
        }
        struct Subtitle: Decodable {
            var codec: String?
            var language: String?
            var forced: Bool?
            var title: String?
        }
        var file_name: String?
        var file_path: String?
        var file_size: Int64?
        var bitrate: Int?
        var container: String?
        var resolution: String?
        var codec_video: String?
        var video_tracks: [Video]?
        var audio_tracks: [Audio]?
        var subtitle_tracks: [Subtitle]?
    }
    var content_id: String?
    var type: String?
    var title: String?
    var series_id: String?
    var series_title: String?
    var imdb_id: String?
    var tmdb_id: String?
    var tvdb_id: String?
    var season_number: Int?
    var episode_number: Int?
    var overview: String?
    var tagline: String?
    var poster_url: String?
    var series_poster_url: String?
    var duration_seconds: Double?
    var runtime: Int?
    var release_date: String?
    var air_date: String?
    var added_at: String?
    var year: Int?
    var content_rating: String?
    var genres: [String]?
    var studios: [String]?
    var cast: [Cast]?
    var crew: [Crew]?
    var versions: [Version]?
}

struct SiloPerson: Decodable {
    var id: String?
    var name: String?
    var photo_url: String?
}

struct SiloCatalogPage: Decodable {
    struct Item: Decodable {
        var content_id: String?
        var title: String?
        var type: String?
        var year: Int?
        var poster_url: String?
        var series_title: String?
        var season_number: Int?
        var episode_number: Int?
    }
    var items: [Item]
}

extension SiloClient {
    /// Media Details for a catalog item. An episode without its own cast uses the show's.
    public func mediaDetails(contentID: String, posterPath: (String) -> String?) async throws -> MediaDetails {
        var item = try await catalogItem(contentID)
        var ids = MediaDetails.ExternalIDs(imdb: item.imdb_id, tmdb: item.tmdb_id, tvdb: item.tvdb_id, show: item.type == "series")
        var showItem: SiloItemDetail?
        if item.type == "episode", let series = item.series_id, let show = try? await catalogItem(series) {
            showItem = show
            if item.cast?.isEmpty ?? true { item.cast = show.cast }
            ids = MediaDetails.ExternalIDs(imdb: show.imdb_id, tmdb: show.tmdb_id, tvdb: show.tvdb_id, show: true)
        }
        var details = Self.details(from: item, posterPath: posterPath)
        details.externalIDs = ids.isEmpty ? nil : ids
        details.parents = try? await ratingParents(of: item, showRating: showItem?.user_rating, showTitle: showItem?.title)
        return details
    }

    /// The season and show above an episode, for rating them: the episode names its show, and the
    /// show's season list gives the season's id.
    public func ratingParents(contentID: String) async throws -> [RatingParent] {
        try await ratingParents(of: try await catalogItem(contentID), showRating: nil, showTitle: nil) ?? []
    }

    func ratingParents(of item: SiloItemDetail, showRating: Int?, showTitle: String?) async throws -> [RatingParent]? {
        guard item.type == "episode", let series = item.series_id, Self.isSafeID(series) else { return nil }
        let show = showTitle ?? item.series_title
        var parents: [RatingParent] = []
        if let number = item.season_number,
           let season = try? await get("api/v2/catalog/series/\(series)/seasons", as: SiloBrowseCards.self).items.first(where: { $0.season_number == number }),
           let id = season.content_id, Self.isSafeID(id) {
            parents.append(RatingParent(id: id, kind: "season", title: season.title ?? "Season \(number)", showTitle: show, season: number))
        }
        parents.append(RatingParent(id: series, kind: "show", title: show ?? "Show", userRating: showRating.flatMap { (1...10).contains($0) ? $0 : nil }))
        return parents
    }

    /// The movies, shows and episodes in the catalog that a person appears in.
    public func credits(personID: String, posterPath: (String) -> String?) async throws -> PersonCredits {
        guard Self.isSafeID(personID) else { throw ServerClientError.notFound }
        let person: SiloPerson? = try? await get("api/v2/catalog/people/\(personID)", as: SiloPerson.self)
        let page = try await get("api/v2/catalog", query: [("source", "person"), ("person_id", personID), ("limit", "100")], as: SiloCatalogPage.self)
        let items = page.items.compactMap { item -> PersonCredits.Item? in
            guard let id = item.content_id else { return nil }
            var subtitle: String?
            if item.type == "episode" {
                let code = item.season_number.flatMap { season in item.episode_number.map { "S\(season) · E\($0)" } }
                subtitle = [item.series_title, code].compactMap { $0 }.joined(separator: " · ")
            }
            return .init(id: id, title: item.title ?? "Untitled", subtitle: subtitle?.isEmpty == true ? nil : subtitle,
                         mediaType: item.type, year: item.year, posterPath: item.poster_url.flatMap { Self.proxied($0, posterPath) })
        }
        return PersonCredits(id: personID, name: person?.name ?? "Unknown", photoPath: person?.photo_url.flatMap { Self.proxied($0, posterPath) }, items: items)
    }

    /// Ends a stream. Silo revokes it at once and tells the player, which shows `reason`.
    public func stopSession(id: String, reason: String) async throws {
        guard Self.isSafeID(id) else { throw ServerClientError.notFound }
        var headers = authHeaders()
        headers.append(("Content-Type", "application/json"))
        let body = try JSONSerialization.data(withJSONObject: ["reason": reason])
        let response = try await transport.send(HTTPRequestData(
            method: "POST", url: baseURL.appending(path: "api/v2/admin/sessions/\(id)/terminate"), headers: headers, body: body, timeout: .seconds(8)
        ))
        try ServerClientError.check(response)
    }

    func catalogItem(_ contentID: String) async throws -> SiloItemDetail {
        guard Self.isSafeID(contentID) else { throw ServerClientError.notFound }
        return try await get("api/v2/catalog/items/\(contentID)", as: SiloItemDetail.self)
    }

    func get<T: Decodable>(_ path: String, query: [(String, String)] = [], as type: T.Type) async throws -> T {
        var components = URLComponents(url: baseURL.appending(path: path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty { components.queryItems = query.map { URLQueryItem(name: $0.0, value: $0.1) } }
        var headers = authHeaders()
        // Silo's viewer catalog and ratings act for a household profile and refuse (422) without one.
        if path.hasPrefix("api/v2/catalog") || path.hasPrefix("api/v2/ratings"), let profile = try await profileID() {
            headers.append(("X-Profile-Id", profile))
        }
        let response = try await transport.send(HTTPRequestData(url: components.url!, headers: headers, timeout: .seconds(8)))
        try ServerClientError.checkExplained(response)
        return try JSONDecoder().decodeBody(T.self, from: response)
    }

    /// The account's primary household profile, asked once per server and key and remembered
    /// while Stark runs. Nil when Silo lists no profiles.
    func profileID() async throws -> String? {
        let cacheKey = "\(baseURL.absoluteString)|\(apiKey?.suffix(8) ?? "")"
        if let known = await SiloProfiles.shared.id(for: cacheKey) { return known }
        var components = URLComponents(url: baseURL.appending(path: "api/v2/profiles"), resolvingAgainstBaseURL: false)!
        components.queryItems = nil
        let response = try await transport.send(HTTPRequestData(url: components.url!, headers: authHeaders(), timeout: .seconds(8)))
        try ServerClientError.checkExplained(response)
        let list = try JSONDecoder().decodeBody(SiloProfileList.self, from: response)
        guard let id = Self.primaryProfile(list) else { return nil }
        await SiloProfiles.shared.store(id, for: cacheKey)
        return id
    }

    static func primaryProfile(_ list: SiloProfileList) -> String? {
        (list.items.first { $0.is_primary == true } ?? list.items.first)?.id
    }

    /// Ids such as `movie:heat-1995` or a UUID. Nothing that changes the path.
    public static func isSafeID(_ id: String) -> Bool {
        !id.isEmpty && id.count <= 200 && id.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || ":-_.".contains($0)) } && !id.contains("..")
    }

    /// Only images on the Silo server go through Stark; other hosts are left out.
    static func proxied(_ url: String, _ posterPath: (String) -> String?) -> String? {
        isImagePath(url) ? posterPath(url) : nil
    }

    static func details(from item: SiloItemDetail, posterPath: (String) -> String?) -> MediaDetails {
        let isEpisode = item.type == "episode"
        let code = item.season_number.flatMap { season in item.episode_number.map { "S\(season) · E\($0)" } }
        let subtitle = isEpisode ? [code, item.title].compactMap { $0 }.joined(separator: " – ") : nil
        let poster = (isEpisode ? item.series_poster_url : nil) ?? item.poster_url
        let files = (item.versions ?? []).map { version in
            let video = version.video_tracks?.first
            let path = version.file_path.map(MediaFormat.split(path:))
            let resolution = video.flatMap { track in
                track.width.flatMap { width in track.height.map { MediaFormat.list("\(width)x\($0)", track.aspect_ratio) ?? "" } }
            }
            let range: String? = video?.dolby_vision?.isOn == true ? "Dolby Vision" : video?.video_range_type.flatMap { $0.uppercased() == "SDR" ? nil : $0.uppercased() }
            let videoLine = MediaFormat.list(
                version.resolution,
                (video?.codec ?? version.codec_video)?.uppercased(),
                video?.bitrate.map { "\(kbps($0)) kbps" },
                video?.frame_rate.map { "\($0) fps" },
                video?.bit_depth.map { "\($0) bit" },
                video?.pixel_format.flatMap(chroma),
                range
            )
            let audio = (version.audio_tracks ?? []).compactMap { track in
                MediaFormat.list(
                    track.language,
                    [track.codec?.uppercased(), track.channels.map(MediaFormat.channels)].compactMap { $0 }.joined(separator: " "),
                    MediaFormat.sample(rate: track.sample_rate, bitDepth: track.bit_depth),
                    track.bitrate.map { "\(kbps($0)) kbps" }
                )
            }
            let subtitles = (version.subtitle_tracks ?? []).compactMap { track in
                MediaFormat.list(
                    [track.language ?? "Unknown", track.forced == true ? "Forced" : nil, track.title].compactMap { $0 }.joined(separator: " "),
                    track.codec?.uppercased()
                )
            }
            return MediaDetails.File(
                name: version.file_name ?? path?.name, folder: path?.folder, sizeBytes: version.file_size, bitrateKbps: version.bitrate,
                container: version.container?.uppercased(), resolution: resolution, video: videoLine, audio: audio, subtitles: subtitles
            )
        }
        let crew = item.crew ?? []
        var details = MediaDetails(
            id: item.content_id ?? "",
            title: (isEpisode ? item.series_title : nil) ?? item.title ?? "Untitled",
            subtitle: subtitle?.isEmpty == true ? nil : subtitle,
            mediaType: item.type,
            summary: item.overview?.isEmpty == false ? item.overview : nil,
            tagline: item.tagline,
            posterPath: poster.flatMap { proxied($0, posterPath) },
            durationSeconds: item.duration_seconds ?? item.runtime.map { Double($0) * 60 },
            released: item.release_date ?? item.air_date,
            added: item.added_at.flatMap(parseDate),
            year: item.year,
            contentRating: item.content_rating,
            genres: item.genres ?? [],
            studios: item.studios ?? [],
            directors: crew.filter { $0.job?.lowercased() == "director" }.compactMap(\.name),
            writers: crew.filter { ["writer", "screenplay", "story", "teleplay"].contains($0.job?.lowercased() ?? "") }.compactMap(\.name),
            cast: (item.cast ?? []).sorted { ($0.order ?? .max) < ($1.order ?? .max) }.compactMap { member in
                guard let id = member.person_id, let name = member.name else { return nil }
                return .init(id: id, name: name, character: member.character, photoPath: member.photo_url.flatMap { proxied($0, posterPath) })
            },
            files: files
        )
        details.userRating = item.user_rating.flatMap { (1...10).contains($0) ? $0 : nil }
        return details
    }

    /// Silo reports some track bitrates in bits per second and some in kilobits.
    static func kbps(_ value: Int) -> Int { value > 100_000 ? value / 1000 : value }

    /// "yuv420p10le" is 4:2:0.
    static func chroma(_ pixelFormat: String) -> String? {
        if pixelFormat.contains("420") { return "4:2:0" }
        if pixelFormat.contains("422") { return "4:2:2" }
        if pixelFormat.contains("444") { return "4:4:4" }
        return nil
    }
}

/// `GET /api/v2/profiles`: the household profiles on the key's account.
struct SiloProfileList: Decodable {
    struct Profile: Decodable {
        var id: String
        var is_primary: Bool?
    }
    var items: [Profile]
}

/// Primary profile ids by server and key, so the viewer catalog costs one extra request per run.
actor SiloProfiles {
    static let shared = SiloProfiles()
    private var ids: [String: String] = [:]
    func id(for key: String) -> String? { ids[key] }
    func store(_ id: String, for key: String) { ids[key] = id }
}

/// A yes-or-no field Silo sends as a boolean or as text: "", "false", "0" and "none" are no;
/// any other text (such as a profile name) is yes.
struct SiloFlag: Decodable, Sendable {
    var isOn: Bool

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let value = try? container.decode(Bool.self) {
            isOn = value
        } else if let value = try? container.decode(String.self) {
            isOn = !["", "false", "0", "no", "none", "off"].contains(value.trimmingCharacters(in: .whitespaces).lowercased())
        } else if let value = try? container.decode(Int.self) {
            isOn = value != 0
        } else {
            isOn = false
        }
    }
}
