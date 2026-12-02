import Foundation
import Testing
@testable import SiloKit
import StarkCore

@Suite struct SiloMatchSignInTests {
    @Test func readsMatchCandidates() throws {
        let result = try JSONDecoder().decode(SiloMatchCandidates.self, from: Data("""
        {"candidates":[
          {"title":"Heat","year":1995,"overview":"Cops and robbers.","match_score":0.93,"image_url":"https://image.tmdb.org/a.jpg",
           "provider_ids":{"tmdb":"949","imdb":"tt0113277"},"sources":["tmdb"]},
          {"title":"No ids","provider_ids":{}}],"truncated":false}
        """.utf8))
        let options = SiloClient.matches(from: result)
        #expect(options.count == 1)
        #expect(options[0].score == 93 && options[0].source == "TMDb")
        #expect(options[0].apply == ["tmdb": "949", "imdb": "tt0113277"])
    }

    @Test func readsDeviceLoginStates() throws {
        func state(_ json: String) throws -> SiloDeviceLoginState {
            try SiloClient.loginState(JSONDecoder().decode(SiloDevicePollResponse.self, from: Data(json.utf8)))
        }
        #expect(try state(#"{"status":"pending","poll_after":5,"opened":false,"profile_id":"","profile_token":"","temporary":false}"#) == .pending)
        let approved = try state(#"{"status":"approved","tokens":{"access_token":"a","refresh_token":"r","expires_in":900,"user":{"id":"u1","username":"ian","role":"admin"}}}"#)
        #expect(approved == .approved(accountID: "u1", username: "ian", tokens: SiloTokens(accessToken: "a", refreshToken: "r", expiresIn: 900)))
        if case .ended = try state(#"{"status":"denied"}"#) {} else { Issue.record("denied should end the sign-in") }
        #expect(throws: (any Error).self) { try state(#"{"status":"approved"}"#) }
    }

    @Test func readsSearchCards() throws {
        let cards = try JSONDecoder().decode(SiloBrowseCards.self, from: Data("""
        {"items":[
          {"content_id":"m1","type":"movie","title":"Heat","year":1995,"poster_url":"/api/v2/images/p1"},
          {"content_id":"e1","type":"episode","title":"Pilot","series_title":"Lost","season_number":1,"episode_number":1,
           "series_poster_url":"/api/v2/images/s1"},
          {"content_id":"b1","type":"audiobook","title":"Book"}]}
        """.utf8))
        let hits = SiloClient.searchHits(cards) { "/p?\($0)" }
        #expect(hits.map(\.kind) == ["movie", "episode"])
        #expect(hits[1].subtitle == "Lost · S1 · E1")
    }
}
