import Foundation
import Testing
@testable import SiloKit
import StarkCore

@Suite struct SiloBrowseTests {
    @Test func cardsBecomeItemsWithTheNextCursor() throws {
        let cards = try JSONDecoder().decode(SiloBrowseCards.self, from: Data("""
        {"items":[{"content_id":"s1","type":"series","title":"Adolescence","year":2025,"poster_url":"/api/v2/images/a"},
          {"content_id":"m1","type":"movie","title":"Heat","year":1995,"poster_url":"https://elsewhere/p.jpg"},
          {"content_id":"b1","type":"audiobook","title":"Book"}],
         "page":{"has_more":true,"next_cursor":"abc"},"total":120}
        """.utf8))
        let page = SiloClient.page(cards) { "p:\($0)" }
        #expect(page.items.map(\.kind) == ["show", "movie"])
        #expect(page.items[0].posterPath == "p:/api/v2/images/a" && page.items[1].posterPath == nil)
        #expect(page.next == "abc" && page.total == 120)
    }

    @Test func seasonsAndEpisodesWithoutAType() throws {
        let cards = try JSONDecoder().decode(SiloBrowseCards.self, from: Data("""
        {"items":[{"content_id":"x1","season_number":1,"episode_count":4},{"content_id":"e1","season_number":1,"episode_number":3,"title":"Pilot","still_url":"/api/v2/images/s"}]}
        """.utf8))
        let page = SiloClient.page(cards) { $0 }
        #expect(page.items[0].kind == "season" && page.items[0].title == "Season 1" && page.items[0].count == 4)
        #expect(page.items[1].kind == "episode" && page.items[1].index == 3 && page.items[1].posterPath == "/api/v2/images/s")
    }

    @Test func posterFromTheAdminCatalog() throws {
        let json = #"{"items":[{"content_id":"ep1","type":"episode","poster_url":"/api/v2/item-posters/s1?exp=1&sig=x"}],"page":{"has_more":false}}"#
        let page = try JSONDecoder().decode(SiloAdminItems.self, from: Data(json.utf8))
        #expect(SiloClient.posterImage(page) == "/api/v2/item-posters/s1?exp=1&sig=x")
        let foreign = #"{"items":[{"content_id":"m1","poster_url":"https://elsewhere.example/p.jpg"}]}"#
        #expect(SiloClient.posterImage(try JSONDecoder().decode(SiloAdminItems.self, from: Data(foreign.utf8))) == nil)
    }

    @Test func primaryProfileForTheViewerCatalog() throws {
        let list = try JSONDecoder().decode(SiloProfileList.self, from: Data(#"{"items":[{"id":"7","is_primary":false},{"id":"3","is_primary":true}]}"#.utf8))
        #expect(SiloClient.primaryProfile(list) == "3")
        let none = try JSONDecoder().decode(SiloProfileList.self, from: Data(#"{"items":[]}"#.utf8))
        #expect(SiloClient.primaryProfile(none) == nil)
    }

    @Test func refusalsCarrySilosReason() {
        let response = HTTPResponseData(status: 422, headers: [], body: Data(#"{"title":"Unprocessable Entity","detail":"X-Profile-Id is required"}"#.utf8))
        #expect(throws: ServerClientError.refused(422, "X-Profile-Id is required")) { try ServerClientError.checkExplained(response) }
    }
}
