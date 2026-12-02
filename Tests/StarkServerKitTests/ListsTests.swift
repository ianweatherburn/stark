import Foundation
import PlexKit
import SiloKit
@testable import StarkServerKit
import Testing

@Suite struct ListsTests {
    @Test func plexEpisodeHeartIsItsShowAndCollectsShowOrSeason() {
        let episode = PlexItemKeys(ratingKey: "20", type: "episode", title: "Pilot", guid: "plex://episode/x", librarySection: "2",
                                   parentRatingKey: "19", parentIndex: 1, grandparentRatingKey: "18", grandparentTitle: "Silo",
                                   grandparentGuid: "plex://show/5f1234")
        let targets = ListsCenter.plexTargets(episode)
        #expect(targets.favorite?.0 == ListTarget(id: "18", kind: "show", title: "Silo"))
        #expect(targets.favorite?.1 == "plex://show/5f1234")
        #expect(targets.collect.map(\.id) == ["18", "19"])
        #expect(targets.collect.map(\.kind) == ["show", "season"])
        #expect(targets.collect[1].title == "Silo · Season 1")
    }

    @Test func plexSeasonCollectsItselfAndHeartsItsShow() {
        let season = PlexItemKeys(ratingKey: "19", type: "season", title: "Season 2", parentRatingKey: "18", parentTitle: "Silo", parentGuid: "plex://show/5f1234")
        let targets = ListsCenter.plexTargets(season)
        #expect(targets.favorite?.0.id == "18")
        #expect(targets.collect == [ListTarget(id: "19", kind: "season", title: "Silo · Season 2")])
    }

    @Test func siloEpisodeUsesItsSeriesAndSeasonsAreLeftOut() {
        let episode = SiloItemFacts(id: "e1", type: "episode", title: "Pilot", seriesID: "s1", seriesTitle: "Silo")
        let targets = ListsCenter.siloTargets(episode)
        #expect(targets.favorite == ListTarget(id: "s1", kind: "show", title: "Silo"))
        #expect(targets.collect == [ListTarget(id: "s1", kind: "show", title: "Silo")])
        #expect(ListsCenter.siloTargets(SiloItemFacts(id: "x", type: "season", title: "Season 1")).favorite == nil)
        #expect(ListsCenter.siloTargets(SiloItemFacts(id: "m1", type: "movie", title: "Heat")).collect.map(\.kind) == ["movie"])
    }
}
