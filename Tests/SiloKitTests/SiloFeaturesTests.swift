import Foundation
import Testing
@testable import SiloKit
import StarkCore

@Suite struct SiloFeaturesTests {
    @Test func librariesKeepMoviesSeriesAndMixedInOrder() throws {
        let list = try JSONDecoder().decode(SiloLibraryList.self, from: Data("""
        {"items":[{"id":"b","name":"TV","type":"series","sort_order":2},{"id":"a","name":"Films","type":"movies","sort_order":1},
          {"id":"c","name":"Kids","type":"mixed","sort_order":3},{"id":"d","name":"Books","type":"audiobooks","sort_order":0},
          {"id":"e","name":"Off","type":"movies","enabled":false}]}
        """.utf8))
        #expect(SiloClient.libraries(list.items).map(\.id) == ["a", "b", "c"])
        #expect(SiloClient.libraries(list.items).map(\.kind) == ["movie", "show", "mixed"])
    }

    @Test func shortUnfinishedPlaysAreLeftOut() throws {
        let page = try JSONDecoder().decode(SiloHistoryPage.self, from: Data("""
        {"items":[
          {"session_id":"1","user_id":"u1","media_item_id":"ep1","media_type":"episode","series_title":"Severance","started_at":"2026-11-01T20:00:00Z","played_seconds":2400},
          {"session_id":"2","user_id":"u1","media_item_id":"m1","media_type":"movie","media_title":"Dune","started_at":"2026-11-01T20:00:00Z","played_seconds":30},
          {"session_id":"3","user_id":"u2","media_item_id":"m1","media_type":"movie","media_title":"Dune","started_at":"2026-11-01T20:00:00Z","played_seconds":30,"completed":true}]}
        """.utf8))
        let plays = page.items.compactMap(SiloClient.play)
        #expect(plays.map(\.itemID) == ["ep1", "m1"])
        #expect(plays[0].groupKey == "Severance" && plays[0].seconds == 2400)
        #expect(plays[1].userID == "u2")
    }

    @Test func recentlyAddedUsesSeriesArtworkForEpisodes() throws {
        let cards = try JSONDecoder().decode(SiloCatalogCards.self, from: Data("""
        {"items":[{"content_id":"e1","type":"episode","title":"Pilot","series_title":"Severance","season_number":1,"episode_number":1,
          "added_at":"2026-11-02T00:00:00Z","poster_url":"/api/still","series_poster_url":"/api/series","series_backdrop_url":"/api/back"},
          {"content_id":"m1","type":"movie","title":"Dune","added_at":"2026-11-03T00:00:00Z","poster_url":"https://elsewhere/p.jpg"}]}
        """.utf8))
        let items = SiloClient.added(cards.items, limit: 10) { "p:\($0)" }
        #expect(items.map(\.id) == ["m1", "e1"])
        #expect(items[0].posterPath == nil)
        #expect(items[1].posterPath == "p:/api/series" && items[1].backdropPath == "p:/api/back" && items[1].show == "Severance")
    }
}
