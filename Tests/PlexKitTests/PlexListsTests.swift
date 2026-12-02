import Foundation
import Testing
@testable import PlexKit
import StarkCore

/// Answers metadata, collection and Watchlist calls.
final class PlexListsTransport: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var requests: [HTTPRequestData] = []
    var sent: [HTTPRequestData] { lock.withLock { requests } }

    func send(_ request: HTTPRequestData) async throws -> HTTPResponseData {
        lock.withLock { requests.append(request) }
        let path = request.url.path()
        if path.hasPrefix("/library/metadata/") {
            return HTTPResponseData(status: 200, body: Data(#"""
            {"MediaContainer":{"Metadata":[
             {"ratingKey":"10","type":"movie","title":"Heat","guid":"plex://movie/5d7768abc","librarySectionID":1,"Collection":[{"tag":"Crime"}]},
             {"ratingKey":"20","type":"episode","title":"Pilot","guid":"plex://episode/x","librarySectionID":"2","parentRatingKey":"19","parentIndex":"1",
              "grandparentRatingKey":"18","grandparentTitle":"Silo","grandparentGuid":"plex://show/5f1234"}]}}
            """#.utf8))
        }
        if path == "/library/sections/1/collections" {
            return HTTPResponseData(status: 200, body: Data(#"""
            {"MediaContainer":{"Metadata":[{"ratingKey":"500","title":"Crime","thumb":"/c/500","subtype":"movie","childCount":"4"},
             {"ratingKey":"501","title":"Recent","smart":"1","subtype":"movie"}]}}
            """#.utf8))
        }
        if path == "/library/sections/watchlist/all" {
            return HTTPResponseData(status: 200, body: Data(#"{"MediaContainer":{"totalSize":2,"Metadata":[{"guid":"plex://movie/5d7768abc"},{"guid":"plex://show/zzz"}]}}"#.utf8))
        }
        return HTTPResponseData(status: 200, body: Data())
    }
}

@Suite struct PlexListsTests {
    let identity = PlexClientIdentity(clientIdentifier: "stark-test", version: "0.8.0")
    func client(_ transport: any HTTPTransport) -> PlexMediaServerClient {
        PlexMediaServerClient(transport: transport, identity: identity, baseURL: URL(string: "http://plex.lan:32400")!, token: "t")
    }

    @Test func readsManyTitlesInOneCall() async throws {
        let transport = PlexListsTransport()
        let keys = try await client(transport).itemKeys(["20", "10", "10", "../x"])
        #expect(transport.sent.count == 1)
        #expect(transport.sent[0].url.path() == "/library/metadata/10,20")
        let movie = try #require(keys.first { $0.ratingKey == "10" })
        #expect(movie.librarySection == "1")
        #expect(movie.collections == ["Crime"])
        let episode = try #require(keys.first { $0.ratingKey == "20" })
        #expect(episode.grandparentGuid == "plex://show/5f1234")
        #expect(episode.parentIndex == 1)
    }

    @Test func plexIDsOnlyForMoviesAndShows() {
        #expect(PlexWatchlist.plexID(guid: "plex://movie/5d7768abc") == "5d7768abc")
        #expect(PlexWatchlist.plexID(guid: "plex://show/5f1234") == "5f1234")
        #expect(PlexWatchlist.plexID(guid: "plex://episode/1") == nil)
        #expect(PlexWatchlist.plexID(guid: "com.plexapp.agents.imdb://tt0113277") == nil)
        #expect(PlexWatchlist.plexID(guid: "plex://movie/../x") == nil)
        #expect(PlexWatchlist.plexID(guid: nil) == nil)
    }

    @Test func listsCollectionsWithSmartFlag() async throws {
        let list = try await client(PlexListsTransport()).collections(section: "1")
        #expect(list.map(\.ratingKey) == ["500", "501"])
        #expect(list[0].smart == false)
        #expect(list[0].count == 4)
        #expect(list[1].smart)
    }

    @Test func addsRemovesAndCreates() async throws {
        let transport = PlexListsTransport()
        let plex = client(transport)
        try await plex.addToCollection("500", ratingKey: "10", machineIdentifier: "abc123")
        try await plex.removeFromCollection("500", ratingKey: "10")
        try await plex.createCollection(title: "Heist films", section: "1", type: 1, ratingKey: "10", machineIdentifier: "abc123")
        let sent = transport.sent
        #expect(sent.map(\.method) == ["PUT", "DELETE", "POST"])
        #expect(sent[0].url.path() == "/library/collections/500/items")
        let uri = URLComponents(url: sent[0].url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "uri" }?.value
        #expect(uri == "server://abc123/com.plexapp.plugins.library/library/metadata/10")
        #expect(sent[1].url.path() == "/library/collections/500/children/10")
        let query = URLComponents(url: sent[2].url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        #expect(query.first { $0.name == "title" }?.value == "Heist films")
        #expect(query.first { $0.name == "smart" }?.value == "0")
        #expect(query.first { $0.name == "sectionId" }?.value == "1")
        await #expect(throws: (any Error).self) { try await plex.addToCollection("500", ratingKey: "10", machineIdentifier: "a/b") }
    }

    @Test func readsAndChangesTheWatchlist() async throws {
        let transport = PlexListsTransport()
        let tv = PlexTVClient(transport: transport, identity: identity)
        let guids = try await tv.watchlistGuids(token: "acct")
        #expect(guids == ["plex://movie/5d7768abc", "plex://show/zzz"])
        #expect(transport.sent[0].url.host() == "discover.provider.plex.tv")
        try await tv.setWatchlisted(plexID: "5d7768abc", on: true, token: "acct")
        try await tv.setWatchlisted(plexID: "5d7768abc", on: false, token: "acct")
        #expect(transport.sent[1].method == "PUT")
        #expect(transport.sent[1].url.path() == "/actions/addToWatchlist")
        #expect(transport.sent[1].url.query() == "ratingKey=5d7768abc")
        #expect(transport.sent[2].url.path() == "/actions/removeFromWatchlist")
        #expect(transport.sent[1].headers.contains { $0.name == "X-Plex-Token" && $0.value == "acct" })
    }
}
