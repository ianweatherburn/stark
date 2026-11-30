import Foundation
import Testing
@testable import StarkServerKit
import StarkCore

@Suite struct FeaturesTests {
    func play(_ day: Int, hour: Int = 20, movie: Bool, group: String, user: String, seconds: Double = 3600) -> HistoryPlay {
        HistoryPlay(at: Date(timeIntervalSince1970: 1_793_491_200 + Double(day) * 86400 + Double(hour) * 3600), // 2026-11-01 00:00 UTC, a Sunday
                    isMovie: movie, itemID: "\(group)-\(day)", groupKey: group, title: group.capitalized, userID: user, seconds: seconds)
    }

    @Test func topPlayedCountsPlaysAndDistinctUsers() {
        let plays = [
            play(0, movie: true, group: "dune", user: "a"), play(1, movie: true, group: "dune", user: "a"), play(2, movie: true, group: "dune", user: "b"),
            play(3, movie: true, group: "arrival", user: "a"), play(4, movie: true, group: "arrival", user: "b"), play(5, movie: true, group: "arrival", user: "c"),
            play(6, movie: true, group: "barbie", user: "a"),
        ]
        let top = FeatureService.top(plays, serverID: "s", kind: .silo, limit: 2)
        #expect(top.map(\.key) == ["arrival", "dune"])
        #expect(top[0].plays == 3 && top[0].users == 3)
        #expect(top[1].users == 2)
        // The newest play is kept for Media details.
        #expect(top[1].itemID == "dune-2")
    }

    @Test func graphsSplitMoviesAndTVByDayMonthWeekdayAndUser() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let first = Date(timeIntervalSince1970: 1_793_491_200)
        let plays = [
            play(0, movie: true, group: "dune", user: "a"),
            play(0, movie: false, group: "show", user: "b", seconds: 1800),
            play(1, movie: false, group: "show", user: "b", seconds: 1800),
            play(30, movie: true, group: "dune", user: "a"),
        ]
        let graphs = FeatureService.graphs(plays, firstDay: first, days: 31, calendar: calendar, names: ["b": "Wendy"])
        #expect(graphs.days.count == 31)
        #expect(graphs.days[0] == GraphBucket(label: "2026-11-01", movies: 1, tv: 1, movieSeconds: 3600, tvSeconds: 1800))
        #expect(graphs.months.map(\.label) == ["2026-11", "2026-12"])
        #expect(graphs.months[1].movies == 1)
        // 1 November 2026 is a Sunday, the last day of the chart's week.
        #expect(graphs.weekdays[6].movies == 1 && graphs.weekdays[6].tv == 1)
        #expect(graphs.weekdays[0].tv == 1)
        #expect(Set(graphs.users.map(\.label)) == ["Wendy", "Unknown user"])
        #expect(graphs.users.first { $0.label == "Wendy" }?.tvSeconds == 3600)
    }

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
