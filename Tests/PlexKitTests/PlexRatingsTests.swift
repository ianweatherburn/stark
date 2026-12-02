import Foundation
import Testing
@testable import PlexKit
import StarkCore

/// Answers library listings page by page, best rated first.
final class RatedLibraryTransport: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var requests: [HTTPRequestData] = []
    var sent: [HTTPRequestData] { lock.withLock { requests } }

    func send(_ request: HTTPRequestData) async throws -> HTTPResponseData {
        lock.withLock { requests.append(request) }
        let path = request.url.path()
        let query = request.url.query() ?? ""
        if path.hasSuffix("/library/sections") {
            return HTTPResponseData(status: 200, body: Data(#"{"MediaContainer":{"Directory":[{"key":"1","type":"movie","title":"Movies"},{"key":"2","type":"show","title":"TV"},{"key":"3","type":"artist","title":"Music"}]}}"#.utf8))
        }
        if path.hasSuffix("/library/sections/1/all") {
            return HTTPResponseData(status: 200, body: Data(#"{"MediaContainer":{"Metadata":[{"ratingKey":"10","type":"movie","title":"Heat","year":1995,"userRating":9.0,"lastRatedAt":1800000000,"thumb":"/t/10"},{"ratingKey":"11","type":"movie","title":"Unrated"}]}}"#.utf8))
        }
        if path.hasSuffix("/library/sections/2/all"), query.contains("type=3") {
            return HTTPResponseData(status: 200, body: Data(#"{"MediaContainer":{"Metadata":[{"ratingKey":"30","type":"season","title":"Season 2","parentTitle":"Silo","index":"2","userRating":8,"thumb":"/t/s2"}]}}"#.utf8))
        }
        if path.hasSuffix("/library/sections/2/all"), query.contains("type=4") {
            return HTTPResponseData(status: 200, body: Data(#"{"MediaContainer":{"Metadata":[{"ratingKey":"20","type":"episode","title":"Pilot","grandparentTitle":"Silo","parentIndex":"1","index":"1","userRating":"7","grandparentThumb":"/t/s"}]}}"#.utf8))
        }
        return HTTPResponseData(status: 200, body: Data(#"{"MediaContainer":{"Metadata":[]}}"#.utf8))
    }
}

@Suite struct PlexRatingsTests {
    func client(_ transport: any HTTPTransport) -> PlexMediaServerClient {
        PlexMediaServerClient(transport: transport, identity: PlexClientIdentity(clientIdentifier: "stark-test", version: "0.7.0"),
                              baseURL: URL(string: "http://plex.lan:32400")!, token: "t")
    }

    @Test func starsFromPlexScale() {
        #expect(PlexRatings.stars(nil) == nil)
        #expect(PlexRatings.stars(0) == nil)
        #expect(PlexRatings.stars(7) == 7)
        #expect(PlexRatings.stars(6.6) == 7)
        #expect(PlexRatings.stars(12) == 10)
    }

    @Test func ratesAndClears() async throws {
        let transport = RecordingPlexTransport()
        let plex = client(transport)
        try await plex.rate(ratingKey: "42", rating: 7)
        try await plex.rate(ratingKey: "42", rating: nil)
        let sent = transport.sent
        #expect(sent.map(\.method) == ["PUT", "PUT"])
        #expect(sent[0].url.path() == "/:/rate")
        #expect(sent[0].url.query()?.contains("key=42") == true)
        #expect(sent[0].url.query()?.contains("identifier=com.plexapp.plugins.library") == true)
        #expect(sent[0].url.query()?.contains("rating=7") == true)
        #expect(sent[1].url.query()?.contains("rating=-1") == true)
        await #expect(throws: (any Error).self) { try await plex.rate(ratingKey: "../x", rating: 3) }
    }

    @Test func readsOnlyTheRatedPartOfEachLibrary() async throws {
        let transport = RatedLibraryTransport()
        let rated = try await client(transport).ratedItems()
        #expect(rated.map(\.ratingKey) == ["10", "30", "20"])
        #expect(rated[0].rating == 9 && rated[0].year == 1995 && rated[0].ratedAt != nil)
        #expect(rated[1].type == "season" && rated[1].showTitle == "Silo" && rated[1].season == 2 && rated[1].episode == nil && rated[1].poster == "/t/s2")
        #expect(rated[2].type == "episode" && rated[2].showTitle == "Silo" && rated[2].season == 1 && rated[2].episode == 1 && rated[2].poster == "/t/s")
        // Movies once, shows as shows, seasons and episodes; music not at all.
        let listings = transport.sent.filter { $0.url.path().hasSuffix("/all") }
        #expect(listings.count == 4)
        #expect(listings.allSatisfy { $0.url.query()?.contains("sort=userRating:desc") == true || $0.url.query()?.contains("sort=userRating%3Adesc") == true })
    }

    @Test func webhookCarriesRatingKey() throws {
        let payload = try JSONDecoder().decode(PlexWebhookPayload.self, from: Data(#"{"event":"media.rate","rating":8,"owner":false,"Account":{"id":55,"title":"Gavin"},"Metadata":{"ratingKey":"10","type":"movie","title":"Heat"}}"#.utf8))
        #expect(payload.metadata?.ratingKey == "10")
        #expect(payload.rating == 8)
    }

    @Test func episodeNamesItsSeasonAndShow() throws {
        let item = try JSONDecoder().decode(PlexLibraryItem.self, from: Data(#"{"ratingKey":"20","type":"episode","title":"Pilot","parentRatingKey":"30","parentTitle":"Season 2","parentIndex":"2","grandparentRatingKey":"40","grandparentTitle":"Silo"}"#.utf8))
        let parents = try #require(PlexMediaServerClient.ratingParents(item))
        #expect(parents.map(\.kind) == ["season", "show"])
        #expect(parents[0].id == "30" && parents[0].season == 2 && parents[0].showTitle == "Silo")
        #expect(parents[1].id == "40" && parents[1].title == "Silo")
        let movie = try JSONDecoder().decode(PlexLibraryItem.self, from: Data(#"{"ratingKey":"10","type":"movie","title":"Heat"}"#.utf8))
        #expect(PlexMediaServerClient.ratingParents(movie) == nil)
    }
}
