import Foundation
import StarkCore

// Actions on one title in a Plex library: refresh its metadata, analyse its media, and choose or
// upload its poster and background. The same calls Plex Web makes from a title's "…" menu.

struct PlexArtworkEnvelope: Decodable {
    struct Container: Decodable {
        var Metadata: [Item]?
    }
    struct Item: Decodable {
        var key: String?
        var ratingKey: String?
        var thumb: String?
        var provider: String?
        var selected: Lenient<Bool>?
    }
    var MediaContainer: Container
}

struct PlexParentEnvelope: Decodable {
    struct Container: Decodable {
        var Metadata: [Item]?
    }
    struct Item: Decodable {
        var type: String?
        var title: String?
        var grandparentRatingKey: String?
        var grandparentTitle: String?
    }
    var MediaContainer: Container
}

extension PlexMediaServerClient {
    private func itemCall(_ method: String, _ path: String, query: [URLQueryItem] = [], body: Data? = nil, contentType: String? = nil,
                          timeout: Duration = .seconds(15)) async throws -> HTTPResponseData {
        var components = URLComponents(url: baseURL.appending(path: path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty { components.queryItems = query }
        var headers = identity.headers(token: token)
        if let contentType { headers.append(("Content-Type", contentType)) }
        let response = try await transport.send(HTTPRequestData(method: method, url: components.url!, headers: headers, body: body, timeout: timeout))
        try ServerClientError.check(response)
        return response
    }

    static func isRatingKey(_ value: String) -> Bool {
        (1...20).contains(value.count) && value.allSatisfy(\.isNumber)
    }

    /// Downloads the title's metadata again from its agents.
    public func refreshItem(ratingKey: String) async throws {
        guard Self.isRatingKey(ratingKey) else { throw ServerClientError.notFound }
        _ = try await itemCall("PUT", "library/metadata/\(ratingKey)/refresh")
    }

    /// Reads the title's media files again for codecs, bitrates and loudness.
    public func analyzeItem(ratingKey: String) async throws {
        guard Self.isRatingKey(ratingKey) else { throw ServerClientError.notFound }
        _ = try await itemCall("PUT", "library/metadata/\(ratingKey)/analyze")
    }

    /// The show an episode or season belongs to, as its rating key and title.
    public func show(of ratingKey: String) async throws -> (id: String, title: String?)? {
        guard Self.isRatingKey(ratingKey) else { throw ServerClientError.notFound }
        let response = try await itemCall("GET", "library/metadata/\(ratingKey)")
        guard let item = try JSONDecoder().decodeBody(PlexParentEnvelope.self, from: response).MediaContainer.Metadata?.first else { return nil }
        guard item.type == "episode", let show = item.grandparentRatingKey, Self.isRatingKey(show) else { return nil }
        return (show, item.grandparentTitle)
    }

    static func artworkPath(_ kind: ArtworkKind) -> (list: String, use: String) {
        kind == .poster ? ("posters", "poster") : ("arts", "art")
    }

    /// Every poster or background Plex offers for a title, with the one in use marked.
    public func artwork(ratingKey: String, kind: ArtworkKind) async throws -> [ArtworkOption] {
        guard Self.isRatingKey(ratingKey) else { throw ServerClientError.notFound }
        let response = try await itemCall("GET", "library/metadata/\(ratingKey)/\(Self.artworkPath(kind).list)")
        return Self.artwork(from: try JSONDecoder().decodeBody(PlexArtworkEnvelope.self, from: response))
    }

    static func artwork(from envelope: PlexArtworkEnvelope) -> [ArtworkOption] {
        (envelope.MediaContainer.Metadata ?? []).compactMap { item in
            guard let value = item.ratingKey, !value.isEmpty else { return nil }
            return ArtworkOption(value: value, preview: item.thumb ?? item.key, provider: item.provider, selected: item.selected?.value == true)
        }
    }

    /// Uses one of the offered images.
    public func useArtwork(ratingKey: String, kind: ArtworkKind, value: String) async throws {
        guard Self.isRatingKey(ratingKey), !value.isEmpty, value.count < 4096 else { throw ServerClientError.notFound }
        _ = try await itemCall("PUT", "library/metadata/\(ratingKey)/\(Self.artworkPath(kind).use)", query: [URLQueryItem(name: "url", value: value)])
    }

    /// Uploads an image; Plex adds it to the title's choices and uses it.
    public func uploadArtwork(ratingKey: String, kind: ArtworkKind, image: Data, format: ImageFormat) async throws {
        guard Self.isRatingKey(ratingKey) else { throw ServerClientError.notFound }
        _ = try await itemCall("POST", "library/metadata/\(ratingKey)/\(Self.artworkPath(kind).list)", body: image, contentType: format.rawValue,
                               timeout: .seconds(60))
    }

    /// A small preview of an offered image, through Plex's photo transcoder, which fetches remote
    /// provider images itself.
    public func artworkPreview(_ preview: String, kind: ArtworkKind) async throws -> HTTPResponseData {
        guard preview.count < 4096, preview.hasPrefix("/library/metadata/") || preview.hasPrefix("https://") || preview.hasPrefix("http://"),
              !preview.contains("..") else { throw ServerClientError.notFound }
        var components = URLComponents(url: baseURL.appending(path: "photo/:/transcode"), resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "url", value: preview),
            URLQueryItem(name: "width", value: kind == .poster ? "240" : "480"),
            URLQueryItem(name: "height", value: kind == .poster ? "360" : "270"),
            URLQueryItem(name: "minSize", value: "1"),
        ]
        var headers = identity.headers(token: token).filter { $0.name != "Accept" }
        headers.append(("Accept", "image/jpeg,image/*"))
        let response = try await transport.send(HTTPRequestData(url: components.url!, headers: headers, timeout: .seconds(10)))
        try ServerClientError.check(response)
        return response
    }
}
