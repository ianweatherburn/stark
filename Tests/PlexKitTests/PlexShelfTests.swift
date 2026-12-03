import Foundation
import Testing
@testable import PlexKit
import StarkCore

@Suite struct PlexShelfTests {
    @Test func sortKeysMatchPlex() {
        #expect(PlexMediaServerClient.shelfSortKey(.lastEpisode, descending: true) == "episode.addedAt:desc")
        #expect(PlexMediaServerClient.shelfSortKey(.rating, descending: true) == "audienceRating:desc")
        #expect(PlexMediaServerClient.shelfSortKey(.released, descending: false) == "originallyAvailableAt")
    }

    @Test func showsFromEpisodesListEachShowOnceAtItsNewestEpisode() throws {
        // A season of one show arriving at once must not crowd out the others (the 3 vs 6 bug).
        var episodes = (1...30).map { index in
            #"{"ratingKey":"e\#(index)","type":"episode","grandparentRatingKey":"s1","grandparentTitle":"Slow Horses","parentIndex":4,"index":\#(index),"grandparentThumb":"/s1","addedAt":\#(1000 + index)}"#
        }
        episodes.append(#"{"ratingKey":"x","type":"episode","grandparentRatingKey":"s2","grandparentTitle":"Severance","parentIndex":2,"index":3,"addedAt":500}"#)
        let page = try JSONDecoder().decode(PlexPageEnvelope.self, from: Data(#"{"MediaContainer":{"Metadata":[\#(episodes.joined(separator: ","))]}}"#.utf8))
        let shows = PlexMediaServerClient.showsFromEpisodes(page.MediaContainer.Metadata ?? [], library: "TV") { "p:\($0)" }
        #expect(shows.map(\.id) == ["s1", "s2"])
        #expect(shows[0].lastEpisode == 30 && shows[0].lastSeason == 4 && shows[0].posterPath == "p:/s1")
        #expect(shows[0].lastEpisodeAt == Date(timeIntervalSince1970: 1030))
    }

    @Test func librariesMergeInSortOrderWithCopiesOnce() {
        let movies = [ShelfItem(id: "1", kind: "movie", title: "Dune", year: 2021, rating: 8.0, libraries: ["Movies"]),
                      ShelfItem(id: "2", kind: "movie", title: "Heat", year: 1995, rating: 9.0, libraries: ["Movies"])]
        let fourK = [ShelfItem(id: "3", kind: "movie", title: "Dune", year: 2021, rating: 8.0, libraries: ["Movies 4K"]),
                     ShelfItem(id: "4", kind: "movie", title: "Alien", year: 1979, libraries: ["Movies 4K"])]
        let merged = PlexMediaServerClient.mergedShelf([movies, fourK], sort: .rating, descending: true, limit: 10)
        #expect(merged.map(\.id) == ["2", "1", "4"])
        #expect(merged[1].libraries == ["Movies", "Movies 4K"])
        #expect(merged[0].libraries == nil)
        let ascending = PlexMediaServerClient.mergedShelf([movies, fourK], sort: .rating, descending: false, limit: 2)
        #expect(ascending.map(\.id) == ["1", "2"])
    }

    @Test func releaseDatesSortByDay() {
        let items = [ShelfItem(id: "a", kind: "movie", title: "A", releaseDate: "2024-03-01"),
                     ShelfItem(id: "b", kind: "movie", title: "B", releaseDate: "2024-11-20"),
                     ShelfItem(id: "c", kind: "movie", title: "C", year: 2023)]
        #expect(ShelfItem.ordered(items, by: .released, descending: true).map(\.id) == ["b", "a", "c"])
    }
}
