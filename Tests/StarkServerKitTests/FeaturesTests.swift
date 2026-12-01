import Foundation
import Testing
@testable import StarkServerKit
import StarkCore

@Suite struct FeaturesTests {
    @Test func librariesFollowTheSavedOrderAndHide() {
        let list = [LibraryInfo(id: "1", name: "Movies", kind: "movie", createdAt: Date(timeIntervalSince1970: 100)), LibraryInfo(id: "2", name: "TV", kind: "show"),
                    LibraryInfo(id: "3", name: "Kids", kind: "movie")]
        var facts = LibraryFacts()
        facts.movies = 12
        facts.oldestAddedAt = Date(timeIntervalSince1970: 500)
        let layout = LibraryLayout(order: ["3", "1"], hidden: ["2"])
        let plex = FeatureService.cards(list, layout: layout, facts: ["1": facts], serverID: "s", plex: true)
        #expect(plex.map(\.id) == ["3", "1", "2"])
        #expect(plex[2].hidden && !plex[0].hidden)
        #expect(plex[1].movies == 12 && plex[1].since == Date(timeIntervalSince1970: 100))
        let silo = FeatureService.cards(list, layout: LibraryLayout(), facts: ["1": facts], serverID: "s", plex: false)
        #expect(silo.map(\.id) == ["1", "2", "3"])
        #expect(silo[0].since == Date(timeIntervalSince1970: 500))
    }

    @Test func librariesAreCountedFromFourAM() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let early = Date(timeIntervalSince1970: 1_793_491_200 + 3 * 3600) // 03:00
        let late = Date(timeIntervalSince1970: 1_793_491_200 + 5 * 3600) // 05:00
        #expect(FeatureService.lastCountTime(now: early, calendar: calendar) == Date(timeIntervalSince1970: 1_793_491_200 - 20 * 3600))
        #expect(FeatureService.lastCountTime(now: late, calendar: calendar) == Date(timeIntervalSince1970: 1_793_491_200 + 4 * 3600))
    }
}
