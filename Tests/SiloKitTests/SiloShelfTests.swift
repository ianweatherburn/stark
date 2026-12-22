import Foundation
import Testing
@testable import SiloKit
import StarkCore

@Suite struct SiloShelfTests {
    @Test func sortFieldsMatchSilo() {
        #expect(SiloClient.shelfSortField(.added, descending: true) == "-added_at")
        #expect(SiloClient.shelfSortField(.released, descending: false) == "release_date")
        #expect(SiloClient.shelfSortField(.lastEpisode, descending: false) == "latest_episode_added")
        // Silo has no plain "rating" sort; its catalog sorts by rating_tmdb, rating_imdb or rating_rt_critic.
        #expect(SiloClient.shelfSortField(.rating, descending: true) == "-rating_tmdb")
    }

    @Test func seriesFromEpisodesListEachSeriesOnce() throws {
        let cards = try JSONDecoder().decode(SiloShelfCards.self, from: Data("""
        {"items":[
          {"content_id":"e1","type":"episode","series_id":"series:a","series_title":"Andor","season_number":2,"episode_number":3,
           "added_at":"2026-12-01T10:00:00Z","series_poster_url":"/api/a"},
          {"content_id":"e2","type":"episode","series_id":"series:a","series_title":"Andor","season_number":2,"episode_number":2,"added_at":"2026-12-01T09:00:00Z"},
          {"content_id":"e3","type":"episode","series_id":"series:b","series_title":"Blue Eye Samurai","season_number":1,"episode_number":1,"added_at":"2026-11-30T09:00:00Z"}],
         "page":{"has_more":false}}
        """.utf8))
        let series = SiloClient.seriesFromEpisodes(cards.items) { "p:\($0)" }
        #expect(series.map(\.id) == ["series:a", "series:b"])
        #expect(series[0].lastEpisode == 3 && series[0].posterPath == "p:/api/a" && series[0].kind == "show")
    }

    @Test func cardsBecomeShelfItems() throws {
        let cards = try JSONDecoder().decode(SiloShelfCards.self, from: Data("""
        {"items":[{"content_id":"series:x","type":"series","title":"X","year":2020,"release_date":"2020-01-05","rating_tmdb":7.9,"added_at":"2026-01-01T00:00:00Z"},
          {"content_id":"movie:y","type":"movie","title":"Y","rating_imdb":6.5},{"content_id":"z","type":"episode","title":"Z"}]}
        """.utf8))
        let items = cards.items.compactMap { SiloClient.shelfItem($0) { "p:\($0)" } }
        #expect(items.map(\.kind) == ["show", "movie"])
        #expect(items[0].rating == 7.9 && items[0].releaseDate == "2020-01-05" && items[1].rating == 6.5)
    }
}
