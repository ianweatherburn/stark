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

    @Test func newestItemsKeepSeriesAndLibrary() throws {
        let cards = try JSONDecoder().decode(SiloCatalogCards.self, from: Data("""
        {"items":[
          {"content_id":"e1","type":"episode","title":"One Way Out","series_id":"s9","series_title":"Andor","season_number":2,"episode_number":3,
           "added_at":"2026-12-13T08:00:00Z","poster_url":"/api/ep","series_poster_url":"/api/series"},
          {"content_id":"m1","type":"movie","title":"Sinners","year":2025,"added_at":"2026-12-13T07:00:00Z","poster_url":"/api/m"},
          {"content_id":"x","type":"movie","title":"No date"}
        ]}
        """.utf8))
        let items = SiloClient.newestItems(cards.items, library: "TV")
        #expect(items.count == 2)
        #expect(items[0].seriesID == "s9" && items[0].series == "Andor" && items[0].season == 2 && items[0].episode == 3)
        #expect(items[0].poster == "/api/series" && items[0].library == "TV")
        #expect(items[1].kind == "movie" && items[1].year == 2025 && items[1].series == nil)
    }
}
