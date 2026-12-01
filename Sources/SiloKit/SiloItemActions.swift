import Foundation
import StarkCore

// Actions on one title in a Silo library: refresh its metadata and choose or upload its poster and
// background (admin item endpoints). Silo has no per-title media analysis.

struct SiloItemImages: Decodable {
    struct Current: Decodable {
        var poster_url: String?
        var backdrop_url: String?
    }
    struct Entry: Decodable {
        var provider_id: String?
        var url: String?
        var original_url: String?
        var type: String?
        var width: Int?
        var height: Int?
    }
    struct Page: Decodable {
        var has_more: Bool?
        var next_cursor: String?
    }
    var current: Current?
    var items: [Entry]
    var page: Page?
}

extension SiloClient {
    /// Rescans the title's folder and refreshes its metadata (Silo's "quick" mode).
    public func refreshItem(contentID: String) async throws {
        guard Self.isSafeID(contentID) else { throw ServerClientError.notFound }
        _ = try await adminRequest("POST", "api/v2/admin/items/\(Self.pathPart(contentID))/refresh-metadata", json: ["mode": "quick"])
    }

    /// The series an episode belongs to.
    public func series(of contentID: String) async throws -> String? {
        let item = try await catalogItem(contentID)
        guard item.type == "episode", let series = item.series_id, Self.isSafeID(series) else { return nil }
        return series
    }

    static func siloType(_ kind: ArtworkKind) -> String { kind == .poster ? "poster" : "backdrop" }

    /// Every poster or background Silo offers for a title (up to 200), with the one in use marked.
    public func artwork(contentID: String, kind: ArtworkKind) async throws -> [ArtworkOption] {
        guard Self.isSafeID(contentID) else { throw ServerClientError.notFound }
        var options: [ArtworkOption] = []
        var cursor: String?
        var pages = 0
        repeat {
            var query = [URLQueryItem(name: "limit", value: "100")]
            if let cursor { query.append(URLQueryItem(name: "cursor", value: cursor)) }
            let response = try await adminRequest("GET", "api/v2/admin/items/\(Self.pathPart(contentID))/images", query: query)
            let page = try JSONDecoder().decodeBody(SiloItemImages.self, from: response)
            options += Self.artwork(from: page, kind: kind)
            cursor = page.page?.has_more == true ? page.page?.next_cursor : nil
            pages += 1
        } while cursor != nil && pages < 2
        return options
    }

    static func artwork(from page: SiloItemImages, kind: ArtworkKind) -> [ArtworkOption] {
        let current = kind == .poster ? page.current?.poster_url : page.current?.backdrop_url
        return page.items.compactMap { entry in
            guard entry.type == siloType(kind), let value = entry.original_url, !value.isEmpty else { return nil }
            return ArtworkOption(value: value, preview: entry.url, provider: entry.provider_id, selected: current != nil && current == value,
                                 width: entry.width, height: entry.height)
        }
    }

    /// Uses one of the offered images.
    public func useArtwork(contentID: String, kind: ArtworkKind, value: String, provider: String?) async throws {
        guard Self.isSafeID(contentID), !value.isEmpty, value.count <= 8192 else { throw ServerClientError.notFound }
        var body: [String: String] = ["original_url": value, "type": Self.siloType(kind)]
        if let provider, !provider.isEmpty { body["provider_id"] = provider }
        _ = try await adminRequest("POST", "api/v2/admin/items/\(Self.pathPart(contentID))/images/apply", json: body)
    }

    /// Uploads an image (JPEG, PNG or WebP, at most 10 MiB) and uses it.
    public func uploadArtwork(contentID: String, kind: ArtworkKind, image: Data, format: ImageFormat) async throws {
        guard Self.isSafeID(contentID) else { throw ServerClientError.notFound }
        let boundary = "stark-" + UUID().uuidString
        var body = Data()
        func add(_ text: String) { body.append(Data(text.utf8)) }
        add("--\(boundary)\r\nContent-Disposition: form-data; name=\"type\"\r\n\r\n\(Self.siloType(kind))\r\n")
        add("--\(boundary)\r\nContent-Disposition: form-data; name=\"image\"; filename=\"artwork.\(format.fileExtension)\"\r\nContent-Type: \(format.rawValue)\r\n\r\n")
        body.append(image)
        add("\r\n--\(boundary)--\r\n")
        let url = baseURL.appending(path: "api/v2/admin/items/\(Self.pathPart(contentID))/images/upload")
        let response = try await transport.send(HTTPRequestData(
            method: "POST", url: url, headers: authHeaders() + [("Content-Type", "multipart/form-data; boundary=\(boundary)")], body: body, timeout: .seconds(60)
        ))
        try Self.checkAdmin(response)
    }

    /// A preview of an offered image: Silo's own paths through the Silo client, other https
    /// addresses (the provider's) fetched directly.
    public func artworkPreview(_ preview: String) async throws -> HTTPResponseData {
        if Self.isImagePath(preview) { return try await image(path: preview) }
        guard let url = URL(string: preview), url.scheme == "https", url.host() != nil, url.user == nil, preview.count < 4096 else {
            throw ServerClientError.notFound
        }
        let response = try await transport.send(HTTPRequestData(url: url, headers: [("Accept", "image/*")], timeout: .seconds(10)))
        try ServerClientError.check(response)
        return response
    }
}
