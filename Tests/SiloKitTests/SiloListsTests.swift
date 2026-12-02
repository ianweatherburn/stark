import Foundation
import Testing
@testable import SiloKit
import StarkCore

@Suite struct SiloListsTests {
    let base = URL(string: "http://silo-lists.lan:8096")!
    static let profiles = (200, #"{"items":[{"id":"p1","name":"Ian","is_primary":true}]}"#, [(name: String, value: String)]())

    @Test func readsFactsInOneCall() async throws {
        let transport = SiloAdminStub([
            "GET /api/v2/admin/catalog/items": (200, #"""
            {"items":[{"content_id":"m1","type":"movie","title":"Heat","library_ids":["L1"]},
             {"content_id":"e1","type":"episode","title":"Pilot","series_id":"s1","series_title":"Silo","library_ids":["L2"]}]}
            """#, []),
        ])
        let silo = SiloClient(transport: transport, baseURL: base, apiKey: "sa_k")
        let facts = try await silo.itemFacts(["m1", "e1", "m1"])
        #expect(transport.requests.count == 1)
        let ids = URLComponents(url: transport.requests[0].url, resolvingAgainstBaseURL: false)?.queryItems?.filter { $0.name == "content_ids" }.compactMap(\.value)
        #expect(ids == ["e1", "m1"])
        #expect(facts.first { $0.id == "e1" }?.seriesID == "s1")
        #expect(facts.first { $0.id == "m1" }?.libraryIDs == ["L1"])
    }

    @Test func favoritesActForTheProfile() async throws {
        let transport = SiloAdminStub([
            "GET /api/v2/profiles": Self.profiles,
            "GET /api/v2/favorites": (200, #"{"items":[{"content_id":"m1"},{"content_id":"s1"}],"page":{"has_more":false}}"#, []),
            "PUT /api/v2/favorites/m2": (204, "", []),
            "DELETE /api/v2/favorites/m1": (204, "", []),
        ])
        let silo = SiloClient(transport: transport, baseURL: base, apiKey: "sa_fav")
        #expect(try await silo.favoriteIDs() == ["m1", "s1"])
        try await silo.setFavorite(contentID: "m2", on: true)
        try await silo.setFavorite(contentID: "m1", on: false)
        let writes = transport.requests.filter { $0.method != "GET" }
        #expect(writes.map(\.method) == ["PUT", "DELETE"])
        #expect(writes.allSatisfy { $0.headers.contains { $0.name == "X-Profile-Id" && $0.value == "p1" } })
        let list = try #require(transport.requests.first { $0.url.path() == "/api/v2/favorites" })
        #expect(list.headers.contains { $0.name == "X-Profile-Id" })
    }

    @Test func offersOnlyManualCollections() async throws {
        let transport = SiloAdminStub([
            "GET /api/v2/profiles": Self.profiles,
            "GET /api/v2/admin/collections": (200, #"""
            {"items":[{"id":"c1","title":"Heists","collection_type":"manual","management_mode":"manual","poster_url":"/artwork/c1.jpg","item_count":3,"library_id":"L1"},
             {"id":"c2","title":"Top rated","collection_type":"smart","library_id":"L1"},
             {"id":"c3","title":"Trending","collection_type":"tmdb","source_url":"tmdb://trending","library_id":"L1"},
             {"id":"c4","title":"Other library","collection_type":"manual","library_id":"L9"}],"groups":[]}
            """#, []),
            "GET /api/v2/catalog/items/m1/collections": (200, #"{"items":[{"id":"c1","source":"library"},{"id":"u9","source":"user"}],"preview_items":[]}"#, []),
        ])
        let silo = SiloClient(transport: transport, baseURL: base, apiKey: "sa_col")
        let list = try await silo.collections(library: "L1")
        #expect(list.map(\.id) == ["c1", "c2", "c3"])
        #expect(list.filter(\.manual).map(\.id) == ["c1"])
        #expect(try await silo.collectionIDs(containing: "m1") == ["c1"])
    }

    @Test func addsRemovesAndCreates() async throws {
        let transport = SiloAdminStub([
            "GET /api/v2/profiles": Self.profiles,
            "PUT /api/v2/admin/collections/c1/items/m1": (204, "", []),
            "DELETE /api/v2/admin/collections/c1/items/m1": (204, "", []),
            "POST /api/v2/admin/collections": (201, #"{"id":"c9","title":"New"}"#, []),
        ])
        let silo = SiloClient(transport: transport, baseURL: base, apiKey: "sa_add")
        try await silo.setInCollection("c1", contentID: "m1", on: true)
        try await silo.setInCollection("c1", contentID: "m1", on: false)
        #expect(try await silo.createCollection(title: "New", library: "L1") == "c9")
        let create = try #require(transport.requests.last)
        let body = try #require(try JSONSerialization.jsonObject(with: create.body ?? Data()) as? [String: String])
        #expect(body == ["title": "New", "collection_type": "manual", "library_id": "L1"])
        await #expect(throws: (any Error).self) { try await silo.setInCollection("c/1", contentID: "m1", on: true) }
    }
}
