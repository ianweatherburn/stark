import Foundation
import Testing
@testable import SiloKit
import StarkCore

@Suite struct SiloItemActionsTests {
    let base = URL(string: "http://silo.lan:8096")!

    static let images = """
    {"current":{"poster_url":"https://image.tmdb.org/t/p/original/a.jpg","backdrop_url":"artwork/x"},
     "items":[
      {"provider_id":"tmdb","url":"https://image.tmdb.org/t/p/w342/a.jpg","original_url":"https://image.tmdb.org/t/p/original/a.jpg","type":"poster",
       "language":"en","width":2000,"height":3000,"rating":5.2},
      {"provider_id":"tmdb","url":"https://image.tmdb.org/t/p/w342/b.jpg","original_url":"https://image.tmdb.org/t/p/original/b.jpg","type":"poster",
       "language":"","width":1000,"height":1500,"rating":4},
      {"provider_id":"tmdb","url":"https://image.tmdb.org/t/p/w780/c.jpg","original_url":"https://image.tmdb.org/t/p/original/c.jpg","type":"backdrop",
       "language":"","width":3840,"height":2160,"rating":4}],
     "page":{"has_more":false}}
    """

    @Test func readsArtworkChoicesOfOneKind() async throws {
        let transport = SiloAdminStub(["GET /api/v2/admin/items/c1/images": (200, Self.images, [])])
        let silo = SiloClient(transport: transport, baseURL: base, apiKey: "sa_k")
        let posters = try await silo.artwork(contentID: "c1", kind: .poster)
        #expect(posters.count == 2)
        #expect(posters[0].selected)
        #expect(posters[1].selected == false)
        #expect(posters[0].preview == "https://image.tmdb.org/t/p/w342/a.jpg")
        #expect(posters[0].width == 2000)
        let backdrops = try await silo.artwork(contentID: "c1", kind: .backdrop)
        #expect(backdrops.map(\.value) == ["https://image.tmdb.org/t/p/original/c.jpg"])
    }

    @Test func appliesAndUploads() async throws {
        let transport = SiloAdminStub([
            "POST /api/v2/admin/items/c1/images/apply": (200, #"{"content_id":"c1","stored_path":"p","thumbhash":"h"}"#, []),
            "POST /api/v2/admin/items/c1/images/upload": (200, #"{"content_id":"c1","stored_path":"p","thumbhash":"h"}"#, []),
            "POST /api/v2/admin/items/c1/refresh-metadata": (202, "{}", []),
        ])
        let silo = SiloClient(transport: transport, baseURL: base, apiKey: "sa_k")
        try await silo.useArtwork(contentID: "c1", kind: .poster, value: "https://image.tmdb.org/t/p/original/b.jpg", provider: "tmdb")
        try await silo.uploadArtwork(contentID: "c1", kind: .backdrop, image: Data([0x89, 0x50, 0x4E, 0x47]), format: .png)
        try await silo.refreshItem(contentID: "c1")
        let apply = try #require(transport.requests.first)
        let body = try #require(try JSONSerialization.jsonObject(with: apply.body ?? Data()) as? [String: String])
        #expect(body == ["original_url": "https://image.tmdb.org/t/p/original/b.jpg", "type": "poster", "provider_id": "tmdb"])
        let upload = transport.requests[1]
        let text = String(decoding: upload.body ?? Data(), as: UTF8.self)
        #expect(text.contains("name=\"type\"\r\n\r\nbackdrop"))
        #expect(text.contains("name=\"image\"; filename=\"artwork.png\""))
        #expect(upload.headers.contains { $0.name == "Content-Type" && $0.value.hasPrefix("multipart/form-data; boundary=") })
        let refresh = transport.requests[2]
        #expect(String(decoding: refresh.body ?? Data(), as: UTF8.self) == #"{"mode":"quick"}"#)
    }
}
