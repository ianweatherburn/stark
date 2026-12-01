import Foundation
import Hummingbird
import NIOCore
import PlexKit
import SiloKit
import StarkCore

// Actions on one title, from the "…" menu on a Now Playing card: refresh its metadata, analyse its
// media (Plex), and choose or upload its poster or background.
//
// Previews of offered artwork go through Stark, by a short-lived id Stark hands out with the list,
// so the browser never names an address for Stark to fetch.

struct ArtworkChoiceResponse: Codable, Sendable {
    var id: String
    var previewURL: String?
    var selected: Bool
    var provider: String?
    var width: Int?
    var height: Int?
}

struct ArtworkResponse: ResponseCodable {
    /// The title the artwork belongs to: the item itself, or for an episode its show when asked.
    var itemID: String
    var kind: String
    var choices: [ArtworkChoiceResponse]
}

struct ArtworkApplyRequest: Decodable {
    var kind: String
    var choice: String
}

struct MatchChoiceResponse: Codable, Sendable {
    var id: String
    var title: String
    var year: Int?
    var summary: String?
    var score: Int?
    var source: String?
    var previewURL: String?
}

struct MatchResponse: ResponseCodable {
    /// The title being matched: the item itself, or an episode's show.
    var itemID: String
    /// What was searched for (the server's own guess when the browser gave nothing).
    var title: String
    var year: Int?
    var choices: [MatchChoiceResponse]
}

struct MatchApplyRequest: Decodable {
    var choice: String
}

/// Fix match results, kept 30 minutes so the browser sends back a token, never the server's ids.
actor MatchChoices {
    struct Entry {
        var serverID: String
        var itemID: String
        var option: MatchOption
        var listedAt: Date
    }
    private var entries: [String: Entry] = [:]
    private let lifetime: TimeInterval = 30 * 60

    func remember(serverID: String, itemID: String, options: [MatchOption], now: Date = Date()) -> [(String, MatchOption)] {
        entries = entries.filter { now.timeIntervalSince($0.value.listedAt) < lifetime }
        if entries.count > 2000 { entries.removeAll() }
        return options.map { option in
            let id = UUID().uuidString.lowercased()
            entries[id] = Entry(serverID: serverID, itemID: itemID, option: option, listedAt: now)
            return (id, option)
        }
    }

    func entry(_ id: String, serverID: String, now: Date = Date()) -> Entry? {
        guard let entry = entries[id], entry.serverID == serverID, now.timeIntervalSince(entry.listedAt) < lifetime else { return nil }
        return entry
    }
}

struct ArtworkUploadRequest: Decodable {
    var kind: String
    /// The image, base64 encoded.
    var data: String
}

/// The artwork choices Stark has listed recently, by the id it gave the browser.
actor ArtworkChoices {
    struct Entry {
        var serverID: String
        var itemID: String
        var kind: ArtworkKind
        var option: ArtworkOption
        var listedAt: Date
    }
    private var entries: [String: Entry] = [:]
    private let lifetime: TimeInterval = 30 * 60

    func remember(serverID: String, itemID: String, kind: ArtworkKind, options: [ArtworkOption], now: Date = Date()) -> [(String, ArtworkOption)] {
        entries = entries.filter { now.timeIntervalSince($0.value.listedAt) < lifetime }
        if entries.count > 4000 { entries.removeAll() }
        return options.map { option in
            let id = UUID().uuidString.lowercased()
            entries[id] = Entry(serverID: serverID, itemID: itemID, kind: kind, option: option, listedAt: now)
            return (id, option)
        }
    }

    func entry(_ id: String, serverID: String, now: Date = Date()) -> Entry? {
        guard let entry = entries[id], entry.serverID == serverID, now.timeIntervalSince(entry.listedAt) < lifetime else { return nil }
        return entry
    }
}

struct ItemActions: Sendable {
    let manage: ServerManagement
    let choices: ArtworkChoices
    let matchChoices: MatchChoices

    static let maxUploadBytes = 10 * 1024 * 1024

    static func kind(_ value: String?) throws -> ArtworkKind {
        guard let value, let kind = ArtworkKind(rawValue: value) else { throw HTTPError(.badRequest, message: "Choose poster or backdrop.") }
        return kind
    }

    func refresh(_ id: String, item: String) async throws -> ActionResponse {
        let status = try await manage.status(id)
        do {
            switch try await manage.client(status) {
            case .plex(let plex): try await plex.refreshItem(ratingKey: item)
            case .silo(let silo): try await silo.refreshItem(contentID: item)
            }
        } catch {
            throw ServerManagement.readable(error)
        }
        return ActionResponse(message: "\(status.name) is refreshing the metadata. Servers > Activity shows the progress.")
    }

    func analyze(_ id: String, item: String) async throws -> ActionResponse {
        let status = try await manage.status(id)
        do {
            switch try await manage.client(status) {
            case .plex(let plex): try await plex.analyzeItem(ratingKey: item)
            case .silo: throw HTTPError(.badRequest, message: "Silo can't analyse a single title.")
            }
        } catch {
            throw ServerManagement.readable(error)
        }
        return ActionResponse(message: "\(status.name) is analysing the media. Servers > Activity shows the progress.")
    }

    func artwork(_ id: String, item: String, kind: ArtworkKind, show: Bool) async throws -> ArtworkResponse {
        let status = try await manage.status(id)
        do {
            var target = item
            let options: [ArtworkOption]
            switch try await manage.client(status) {
            case .plex(let plex):
                if show, let parent = try await plex.show(of: item) { target = parent.id }
                options = try await plex.artwork(ratingKey: target, kind: kind)
            case .silo(let silo):
                if show, let series = try await silo.series(of: item) { target = series }
                options = try await silo.artwork(contentID: target, kind: kind)
            }
            let listed = await choices.remember(serverID: id, itemID: target, kind: kind, options: options)
            return ArtworkResponse(itemID: target, kind: kind.rawValue, choices: listed.map { choice, option in
                let preview: String?
                if let raw = option.preview, raw.hasPrefix("data:image/"), raw.count < 200_000 {
                    preview = raw
                } else if option.preview != nil {
                    preview = "/api/servers/\(id)/artwork/\(choice)"
                } else {
                    preview = nil
                }
                return ArtworkChoiceResponse(id: choice, previewURL: preview, selected: option.selected, provider: option.provider,
                                             width: option.width, height: option.height)
            })
        } catch {
            throw ServerManagement.readable(error)
        }
    }

    func preview(_ id: String, choice: String) async throws -> HTTPResponseData {
        guard let entry = await choices.entry(choice, serverID: id), let preview = entry.option.preview else { throw HTTPError(.notFound) }
        let status = try await manage.status(id)
        switch try await manage.client(status) {
        case .plex(let plex): return try await plex.artworkPreview(preview, kind: entry.kind)
        case .silo(let silo): return try await silo.artworkPreview(preview)
        }
    }

    func apply(_ id: String, item: String, request: ArtworkApplyRequest) async throws -> ActionResponse {
        let kind = try Self.kind(request.kind)
        guard let entry = await choices.entry(request.choice, serverID: id), entry.itemID == item, entry.kind == kind else {
            throw HTTPError(.conflict, message: "That list of artwork has expired. Open Edit artwork again.")
        }
        let status = try await manage.status(id)
        do {
            switch try await manage.client(status) {
            case .plex(let plex): try await plex.useArtwork(ratingKey: item, kind: kind, value: entry.option.value)
            case .silo(let silo): try await silo.useArtwork(contentID: item, kind: kind, value: entry.option.value, provider: entry.option.provider)
            }
        } catch {
            throw ServerManagement.readable(error)
        }
        return ActionResponse(message: kind == .poster ? "Poster changed." : "Background changed.")
    }

    /// Fix match: searches the server's agents. With no title, uses the server's own guess.
    func matches(_ id: String, item: String, title: String?, year: Int?) async throws -> MatchResponse {
        let status = try await manage.status(id)
        let trimmed = title?.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200).description
        do {
            let target: String
            let hint: MatchHint
            let options: [MatchOption]
            switch try await manage.client(status) {
            case .plex(let plex):
                (target, hint) = try await plex.matchTarget(item)
                let search = trimmed.flatMap { $0.isEmpty ? nil : MatchHint(title: $0, year: year) } ?? hint
                options = search.title.isEmpty ? [] : try await plex.matches(ratingKey: target, title: search.title, year: search.year)
            case .silo(let silo):
                (target, hint) = try await silo.matchTarget(item)
                let search = trimmed.flatMap { $0.isEmpty ? nil : MatchHint(title: $0, year: year) } ?? hint
                options = search.title.isEmpty ? [] : try await silo.matches(contentID: target, title: search.title, year: search.year)
            }
            let searched = trimmed.flatMap { $0.isEmpty ? nil : MatchHint(title: $0, year: year) } ?? hint
            let listed = await matchChoices.remember(serverID: id, itemID: target, options: options)
            let previews = await choices.remember(
                serverID: id, itemID: target, kind: .poster,
                options: options.map { ArtworkOption(value: "", preview: $0.thumb) }
            )
            return MatchResponse(itemID: target, title: searched.title, year: searched.year, choices: zip(listed, previews).map { pair in
                let ((choice, option), (previewID, _)) = pair
                let preview: String? = option.thumb.map { thumb in
                    thumb.hasPrefix("data:image/") && thumb.count < 200_000 ? thumb : "/api/servers/\(id)/artwork/\(previewID)"
                }
                return MatchChoiceResponse(id: choice, title: option.title, year: option.year, summary: option.summary.map { String($0.prefix(400)) },
                                           score: option.score, source: option.source, previewURL: preview)
            })
        } catch {
            throw ServerManagement.readable(error)
        }
    }

    func applyMatch(_ id: String, item: String, request: MatchApplyRequest) async throws -> ActionResponse {
        guard let entry = await matchChoices.entry(request.choice, serverID: id), entry.itemID == item else {
            throw HTTPError(.conflict, message: "Those results have expired. Search again.")
        }
        let status = try await manage.status(id)
        do {
            switch try await manage.client(status) {
            case .plex(let plex): try await plex.applyMatch(ratingKey: item, apply: entry.option.apply)
            case .silo(let silo): try await silo.applyMatch(contentID: item, providerIDs: entry.option.apply)
            }
        } catch {
            throw ServerManagement.readable(error)
        }
        let year = entry.option.year.map { " (\($0))" } ?? ""
        return ActionResponse(message: "Matched to \(entry.option.title)\(year). \(status.name) is downloading its metadata, which can take a minute.")
    }

    func upload(_ id: String, item: String, request: ArtworkUploadRequest) async throws -> ActionResponse {
        let kind = try Self.kind(request.kind)
        guard let image = Data(base64Encoded: request.data, options: .ignoreUnknownCharacters), !image.isEmpty else {
            throw HTTPError(.badRequest, message: "Stark couldn't read that image.")
        }
        guard image.count <= Self.maxUploadBytes else { throw HTTPError(.contentTooLarge, message: "Images can be at most 10 MB.") }
        guard let format = ImageFormat.sniff(image) else { throw HTTPError(.unsupportedMediaType, message: "Use a JPEG, PNG or WebP image.") }
        let status = try await manage.status(id)
        do {
            switch try await manage.client(status) {
            case .plex(let plex): try await plex.uploadArtwork(ratingKey: item, kind: kind, image: image, format: format)
            case .silo(let silo): try await silo.uploadArtwork(contentID: item, kind: kind, image: image, format: format)
            }
        } catch {
            throw ServerManagement.readable(error)
        }
        return ActionResponse(message: kind == .poster ? "Poster uploaded and in use." : "Background uploaded and in use.")
    }
}

func addItemActionRoutes(_ group: RouterGroup<StarkRequestContext>, _ services: StarkServices) {
    let actions = ItemActions(manage: ServerManagement(services: services), choices: ArtworkChoices(), matchChoices: MatchChoices())
    @Sendable func ids(_ context: StarkRequestContext) throws -> (String, String) {
        (try ServerManagement.validID(context.parameters.get("id")), try ServerManagement.validID(context.parameters.get("itemId"), extra: "-_.:"))
    }

    group.post("servers/{id}/items/{itemId}/refresh") { _, context -> ActionResponse in
        let (id, item) = try ids(context)
        return try await actions.refresh(id, item: item)
    }

    group.post("servers/{id}/items/{itemId}/analyze") { _, context -> ActionResponse in
        let (id, item) = try ids(context)
        return try await actions.analyze(id, item: item)
    }

    group.get("servers/{id}/items/{itemId}/artwork") { request, context -> ArtworkResponse in
        let (id, item) = try ids(context)
        let kind = try ItemActions.kind(request.uri.queryParameters.get("kind"))
        return try await actions.artwork(id, item: item, kind: kind, show: request.uri.queryParameters.get("show") == "1")
    }

    group.post("servers/{id}/items/{itemId}/artwork") { request, context -> ActionResponse in
        let (id, item) = try ids(context)
        let body = try await request.decode(as: ArtworkApplyRequest.self, context: context)
        return try await actions.apply(id, item: item, request: body)
    }

    group.get("servers/{id}/items/{itemId}/match") { request, context -> MatchResponse in
        let (id, item) = try ids(context)
        let year = request.uri.queryParameters.get("year").flatMap { Int($0) }.flatMap { (1870...2200).contains($0) ? $0 : nil }
        return try await actions.matches(id, item: item, title: request.uri.queryParameters.get("title"), year: year)
    }

    group.post("servers/{id}/items/{itemId}/match") { request, context -> ActionResponse in
        let (id, item) = try ids(context)
        let body = try await request.decode(as: MatchApplyRequest.self, context: context)
        let result = try await actions.applyMatch(id, item: item, request: body)
        await services.audit.record("item.match", detail: "\(id) \(item)", ip: context.clientIP)
        return result
    }

    group.post("servers/{id}/items/{itemId}/artwork/upload") { request, context -> ActionResponse in
        let (id, item) = try ids(context)
        let buffer = try await request.body.collect(upTo: ItemActions.maxUploadBytes * 4 / 3 + 4096)
        let body: ArtworkUploadRequest
        do {
            body = try JSONDecoder().decode(ArtworkUploadRequest.self, from: Data(buffer: buffer))
        } catch {
            throw HTTPError(.badRequest, message: "Stark couldn't read that image.")
        }
        return try await actions.upload(id, item: item, request: body)
    }

    group.get("servers/{id}/artwork/{choice}") { _, context -> Response in
        let id = try ServerManagement.validID(context.parameters.get("id"))
        let choice = try ServerManagement.validID(context.parameters.get("choice"))
        let image: HTTPResponseData
        do {
            image = try await actions.preview(id, choice: choice)
        } catch {
            throw HTTPError(.notFound)
        }
        let type = image.headers.first { $0.name.lowercased() == "content-type" }?.value ?? "image/jpeg"
        guard type.lowercased().hasPrefix("image/"), !type.lowercased().contains("svg") else { throw HTTPError(.notFound) }
        return Response(
            status: .ok,
            headers: [.contentType: type, .cacheControl: "private, max-age=1800"],
            body: .init(byteBuffer: ByteBuffer(bytes: image.body))
        )
    }
}
