import Foundation
import Testing
@testable import PlexKit
import StarkCore

@Suite struct PlexMatchSearchTests {
    @Test func readsMatchResults() throws {
        let envelope = try JSONDecoder().decode(PlexMatchEnvelope.self, from: Data("""
        {"MediaContainer":{"size":2,"SearchResult":[
          {"guid":"plex://movie/5d7768","name":"Inception","year":2010,"score":"100","thumb":"https://metadata-static.plex.tv/p.jpg","summary":"Dreams."},
          {"guid":"com.plexapp.agents.themoviedb://27205?lang=en","name":"Inception","year":"2010","score":90},
          {"name":"No guid"}]}}
        """.utf8))
        let options = PlexMediaServerClient.matches(from: envelope)
        #expect(options.count == 2)
        #expect(options[0].apply == ["guid": "plex://movie/5d7768", "name": "Inception", "year": "2010"])
        #expect(options[0].score == 100 && options[0].source == "Plex" && options[0].thumb == "https://metadata-static.plex.tv/p.jpg")
        #expect(options[1].source == "TMDb" && options[1].year == 2010)
    }

    @Test func matchUsesTheRightCalls() async throws {
        let transport = RecordingPlexTransport()
        let plex = PlexMediaServerClient(transport: transport, identity: PlexClientIdentity(clientIdentifier: "stark-test", version: "0.6.0"),
                                         baseURL: URL(string: "http://plex.lan:32400")!, token: "t")
        try await plex.applyMatch(ratingKey: "42", apply: ["guid": "plex://movie/abc", "name": "Heat", "year": "1995"])
        await #expect(throws: ServerClientError.self) { try await plex.applyMatch(ratingKey: "42", apply: [:]) }
        let sent = transport.sent.map { "\($0.method) \($0.url.path())?\($0.url.query() ?? "")" }
        #expect(sent == ["PUT /library/metadata/42/match?guid=plex://movie/abc&name=Heat&year=1995"])
    }

    @Test func readsSearchHubs() throws {
        let envelope = try JSONDecoder().decode(PlexSearchEnvelope.self, from: Data("""
        {"MediaContainer":{"Hub":[
          {"type":"episode","Metadata":[{"ratingKey":"9","type":"episode","title":"Pilot","grandparentTitle":"Lost","parentIndex":1,"index":1,
            "grandparentThumb":"/library/metadata/7/thumb/1","librarySectionTitle":"TV Shows"}]},
          {"type":"actor","Metadata":[{"ratingKey":"1","type":"actor","title":"Someone"}]},
          {"type":"movie","Metadata":[{"ratingKey":"5","type":"movie","title":"Heat","year":1995,"thumb":"/library/metadata/5/thumb/2","librarySectionTitle":"Movies"}]}]}}
        """.utf8))
        let hits = PlexMediaServerClient.searchHits(envelope) { "/p?\($0)" }
        #expect(hits.map(\.id) == ["5", "9"])
        #expect(hits[0].library == "Movies" && hits[0].year == 1995 && hits[0].posterPath == "/p?/library/metadata/5/thumb/2")
        #expect(hits[1].subtitle == "Lost · S1 · E1" && hits[1].posterPath == "/p?/library/metadata/7/thumb/1")
    }

    @Test func readsExternalIDs() {
        let ids = MediaDetails.ExternalIDs.plex(guids: ["imdb://tt0113277", "tmdb://949", "tvdb://123", "plex://movie/x"], show: false)
        #expect(ids.imdb == "tt0113277" && ids.tmdb == "949" && ids.tvdb == "123")
        let legacy = MediaDetails.ExternalIDs.plex(guids: ["com.plexapp.agents.thetvdb://81189/1/2?lang=en"], show: true)
        #expect(legacy.tvdb == "81189" && legacy.imdb == nil)
        #expect(MediaDetails.ExternalIDs(imdb: "nm123", tmdb: "12a", show: false).isEmpty)
    }
}
