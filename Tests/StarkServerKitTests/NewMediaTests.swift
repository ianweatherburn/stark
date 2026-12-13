import Foundation
import HTTPTypes
import Hummingbird
import HummingbirdTesting
import NIOCore
import PlexKit
import SiloKit
import StarkCore
import Testing
@testable import StarkServerKit

@Suite struct NewMediaWordingTests {
    func episode(_ season: Int, _ number: Int, title: String = "Episode") -> NewMediaArrival {
        NewMediaArrival(kind: .episode, key: "e\(season)-\(number)", title: title, showKey: "s", showTitle: "The Summit", season: season, episode: number)
    }

    @Test func rangesArePaddedAndSplitAtGaps() {
        #expect(NewMediaCollector.episodeRanges([(1, 1), (1, 2), (1, 3), (1, 4), (1, 6)]) == "S01E01–E04, S01E06")
        #expect(NewMediaCollector.episodeRanges([(2, 1), (1, 9), (1, 10), (1, 12), (1, 13)]) == "S01E09–E10, S01E12–E13, S02E01")
        #expect(NewMediaCollector.episodeRanges([(12, 100), (12, 101)]) == "S12E100–E101")
        // Duplicates count once.
        #expect(NewMediaCollector.episodeRanges([(1, 3), (1, 3)]) == "S01E03")
    }

    @Test func showMessageHasRangesAndATally() {
        let episodes = [1, 2, 3, 4, 6].map { episode(1, $0) }
        #expect(NewMediaCollector.showBody(show: "The Summit", year: 2023, episodes: episodes, library: "Shows")
            == "The Summit (2023) · S01E01–E04, S01E06 added to Shows (5 episodes).")
        #expect(NewMediaCollector.showBody(show: "The Summit", year: nil, episodes: [episode(1, 1, title: "Premiere: Days 1-2")], library: "Shows")
            == "The Summit · S01E01 · Premiere: Days 1-2 added to Shows (1 episode).")
        // A title that already carries its year doesn't get it twice.
        #expect(NewMediaCollector.showBody(show: "The Summit (US) (2024)", year: 2024, episodes: [episode(1, 1), episode(1, 2)], library: nil)
            == "The Summit (US) (2024) · S01E01–E02 added (2 episodes).")
    }

    @Test func moviesAreEachListedOnce() {
        let heat = NewMediaArrival(kind: .movie, key: "1", title: "Heat", year: 1995, library: "Movies")
        let heat4K = NewMediaArrival(kind: .movie, key: "2", title: "Heat", year: 1995, library: "Movies 4K")
        let dune = NewMediaArrival(kind: .movie, key: "3", title: "Dune", year: 2021, library: "Movies")
        let alien = NewMediaArrival(kind: .movie, key: "4", title: "Alien", year: 1979, library: "Movies")
        #expect(NewMediaCollector.moviesBody([heat]) == "Heat (1995) added to Movies.")
        #expect(NewMediaCollector.moviesBody([heat, dune, alien]) == "3 movies added to Movies: Heat (1995), Dune (2021), Alien (1979).")
        #expect(NewMediaCollector.moviesBody([heat, heat4K, dune]) == "2 movies added to Movies and Movies 4K: Heat (1995), Dune (2021).")
    }

    @Test func plexWebhookItemsBecomeArrivals() throws {
        let json = """
        {"event":"library.new","Metadata":{"type":"show","ratingKey":"500","title":"The Summit","year":2023,"librarySectionID":2,
         "librarySectionTitle":"Shows","thumb":"/library/metadata/500/thumb/1"}}
        """
        let show = try #require(try JSONDecoder().decode(PlexWebhookPayload.self, from: Data(json.utf8)).metadata)
        let arrival = try #require(NewMediaArrival(plex: show))
        #expect(arrival.kind == .show)
        #expect(arrival.showKey == "500")
        #expect(arrival.librarySectionID == "2")
        #expect(arrival.showYear == 2023)

        let episodeJSON = """
        {"event":"library.new","Metadata":{"type":"episode","ratingKey":"501","grandparentRatingKey":"500","title":"Premiere",
         "grandparentTitle":"The Summit","parentIndex":1,"index":1,"librarySectionID":"2","grandparentThumb":"/g"}}
        """
        let episode = try #require(try JSONDecoder().decode(PlexWebhookPayload.self, from: Data(episodeJSON.utf8)).metadata)
        let episodeArrival = try #require(NewMediaArrival(plex: episode))
        #expect(episodeArrival.kind == .episode)
        #expect(episodeArrival.showKey == "500")
        #expect(episodeArrival.librarySectionID == "2")
        #expect(episodeArrival.posterImage == "/g")
        #expect(NewMediaCollector.groupKey(arrival, serverID: "p") == NewMediaCollector.groupKey(episodeArrival, serverID: "p"))
    }

    @Test func groupingChoicesAreChecked() {
        #expect(NewMediaGrouping().isValid)
        #expect(NewMediaGrouping(quietMinutes: 10, maxMinutes: 10).isValid)
        #expect(!NewMediaGrouping(quietMinutes: 10, maxMinutes: 5).isValid)
        #expect(!NewMediaGrouping(quietMinutes: 3, maxMinutes: 15).isValid)
    }
}

@Suite struct NewMediaCollectorTests {
    let harness = WebhookAndAlertTests()

    static func appriseBodies(_ transport: RecordingTransport) -> [String] {
        transport.requests.filter { $0.url.absoluteString.contains("/notify/") }.compactMap { request in
            (try? JSONSerialization.jsonObject(with: request.body ?? Data()) as? [String: String])?["body"]
        }
    }

    static func showArrival() -> NewMediaArrival {
        NewMediaArrival(kind: .show, key: "500", title: "The Summit", showKey: "500", showTitle: "The Summit", showYear: 2023,
                        library: "Shows", librarySectionID: "2", posterImage: "/library/metadata/500/thumb/1")
    }

    static func found(_ numbers: [Int]) -> [PlexAddedEpisode] {
        numbers.map { PlexAddedEpisode(ratingKey: "ep\($0)", title: "Day \($0)", show: "The Summit", season: 1, episode: $0, library: "Shows") }
    }

    @Test func showWebhooksBecomeOneMessageWithEpisodes() async throws {
        try await harness.withHarness { harness in
            let collector = harness.services.newMedia
            _ = try await harness.services.alerts.update(["plex.library.new": AlertRoute(apprise: true, events: true)])
            let lookups = LockedBox<[String]>([])
            let answer = LockedBox<[PlexAddedEpisode]>(Self.found([1, 2, 3, 4, 6]))
            await collector.setEpisodeLookup { server, section, show, _ in
                lookups.mutate { $0.append("\(server)|\(section ?? "-")|\(show)") }
                return answer.value
            }
            let start = Date(timeIntervalSince1970: 1_000_000)
            // Plex's webhooks at 10:29: the show, and its first episode.
            await collector.add(Self.showArrival(), kind: .plexLibraryNew, serverID: "p", serverName: "RIVENDELL", now: start)
            await collector.add(
                NewMediaArrival(kind: .episode, key: "ep1", title: "Day 1", showKey: "500", showTitle: "The Summit", season: 1, episode: 1, library: "Shows"),
                kind: .plexLibraryNew, serverID: "p", serverName: "RIVENDELL", now: start.addingTimeInterval(5)
            )
            await collector.flushDue(now: start.addingTimeInterval(60))
            #expect(Self.appriseBodies(harness.transport).isEmpty)
            await collector.flushDue(now: start.addingTimeInterval(125))
            #expect(Self.appriseBodies(harness.transport) == ["The Summit (2023) · S01E01–E04, S01E06 added to Shows (5 episodes)."])
            #expect(lookups.value == ["p|2|500"])
            let event = try #require(try await harness.services.alerts.recentEvents().first)
            #expect(event.title == "New on RIVENDELL")

            // A later show webhook with nothing new sends nothing.
            await collector.add(Self.showArrival(), kind: .plexLibraryNew, serverID: "p", serverName: "RIVENDELL", now: start.addingTimeInterval(300))
            await collector.flushDue(now: start.addingTimeInterval(500))
            #expect(Self.appriseBodies(harness.transport).count == 1)

            // One with a new episode names only that one.
            answer.mutate { $0 = Self.found([1, 2, 3, 4, 5, 6]) }
            await collector.add(Self.showArrival(), kind: .plexLibraryNew, serverID: "p", serverName: "RIVENDELL", now: start.addingTimeInterval(600))
            await collector.flushDue(now: start.addingTimeInterval(800))
            #expect(Self.appriseBodies(harness.transport).last == "The Summit (2023) · S01E05 · Day 5 added to Shows (1 episode).")
            #expect(await collector.pendingCount == 0)
        }
    }

    @Test func aLongImportIsSentAtTheLongestWait() async throws {
        try await harness.withHarness { harness in
            let collector = harness.services.newMedia
            _ = try await harness.services.alerts.update(["plex.library.new": AlertRoute(apprise: false, events: true)])
            let start = Date(timeIntervalSince1970: 2_000_000)
            for minute in 0..<20 {
                let now = start.addingTimeInterval(TimeInterval(minute * 60))
                await collector.add(
                    NewMediaArrival(kind: .episode, key: "e\(minute)", title: "E", showKey: "9", showTitle: "Long", season: 1, episode: minute + 1, library: "Shows"),
                    kind: .plexLibraryNew, serverID: "p", serverName: "W", now: now
                )
                await collector.flushDue(now: now.addingTimeInterval(1))
            }
            let events = try await harness.services.alerts.recentEvents()
            // Sent once 15 minutes after the first, then the rest after the quiet period.
            #expect(events.count == 1)
            #expect(events.first?.body == "Long · S01E01–E16 added to Shows (16 episodes).")
            await collector.flushDue(now: start.addingTimeInterval(19 * 60 + 121))
            #expect(try await harness.services.alerts.recentEvents().first?.body == "Long · S01E17–E20 added to Shows (4 episodes).")
        }
    }

    @Test func showAloneWhenEpisodesCantBeFound() async throws {
        try await harness.withHarness { harness in
            let collector = harness.services.newMedia
            _ = try await harness.services.alerts.update(["plex.library.new": AlertRoute(apprise: false, events: true)])
            await collector.setEpisodeLookup { _, _, _, _ in nil }
            await collector.add(Self.showArrival(), kind: .plexLibraryNew, serverID: "p", serverName: "W")
            await collector.flushAll()
            #expect(try await harness.services.alerts.recentEvents().first?.body == "The Summit (2023) added to Shows.")
            await collector.add(Self.showArrival(), kind: .plexLibraryNew, serverID: "p", serverName: "W")
            await collector.flushAll()
            #expect(try await harness.services.alerts.recentEvents().count == 1)
        }
    }

    @Test func nothingIsHeldWhileTheAlertIsOff() async throws {
        try await harness.withHarness { harness in
            let collector = harness.services.newMedia
            await collector.add(Self.showArrival(), kind: .plexLibraryNew, serverID: "p", serverName: "W")
            #expect(await collector.pendingCount == 0)
        }
    }

    @Test func siloChecksStartFromWhereTheLibraryStands() async throws {
        try await harness.withHarness { harness in
            let watcher = harness.services.siloNewMedia
            _ = try await harness.services.alerts.update(["silo.library.new": AlertRoute(apprise: true, events: true)])
            let base = Date(timeIntervalSince1970: 3_000_000)
            func item(_ id: String, _ episode: Int, _ offset: TimeInterval) -> SiloAddedItem {
                SiloAddedItem(id: id, kind: "episode", title: "Ep \(episode)", seriesID: "ser1", series: "Andor", season: 2, episode: episode,
                              addedAt: base.addingTimeInterval(offset), library: "TV")
            }
            let old = [item("a", 1, 0)]
            await watcher.note(old, serverID: "s", serverName: "HOBBITON", library: "lib")
            #expect(await harness.services.newMedia.pendingCount == 0)
            let movie = SiloAddedItem(id: "m", kind: "movie", title: "Sinners", year: 2025, addedAt: base.addingTimeInterval(30), library: "Films")
            await watcher.note(old + [item("b", 2, 10), item("c", 3, 20)], serverID: "s", serverName: "HOBBITON", library: "lib")
            await watcher.note([movie], serverID: "s", serverName: "HOBBITON", library: "films")
            await watcher.note([movie, SiloAddedItem(id: "n", kind: "movie", title: "Weapons", year: 2025, addedAt: base.addingTimeInterval(40), library: "Films")],
                               serverID: "s", serverName: "HOBBITON", library: "films")
            // The same items again aren't new.
            await watcher.note(old + [item("b", 2, 10), item("c", 3, 20)], serverID: "s", serverName: "HOBBITON", library: "lib")
            await harness.services.newMedia.flushAll()
            #expect(Self.appriseBodies(harness.transport) == ["Andor · S02E02–E03 added to TV (2 episodes).", "Weapons (2025) added to Films."])
            #expect(try await harness.services.alerts.recentEvents().first?.kind == "silo.library.new")
        }
    }

    @Test func groupingSettingRoute() async throws {
        try await harness.withHarness { harness in
            try await harness.app.test(.live) { client in
                let cookie = try await WebhookAndAlertTests.signIn(harness, client)
                var headers = RouterTests.json
                headers[.cookie] = cookie
                try await client.execute(uri: "/api/settings/alerts", method: .get, headers: headers) { response in
                    #expect(response.status == .ok)
                    let text = String(buffer: response.body)
                    #expect(text.contains(#""quietMinutes":2"#))
                    #expect(text.contains(#""maxMinutes":15"#))
                    #expect(text.contains(#""source":"library""#))
                }
                try await client.execute(uri: "/api/settings/alerts/grouping", method: .put, headers: headers,
                                         body: ByteBuffer(string: #"{"quietMinutes":10,"maxMinutes":5}"#)) { response in
                    #expect(response.status == .badRequest)
                }
                try await client.execute(uri: "/api/settings/alerts/grouping", method: .put, headers: headers,
                                         body: ByteBuffer(string: #"{"quietMinutes":5,"maxMinutes":30}"#)) { response in
                    #expect(response.status == .ok)
                }
                #expect(await harness.services.newMedia.grouping() == NewMediaGrouping(quietMinutes: 5, maxMinutes: 30))
            }
        }
    }
}

/// A value tests change from inside a sendable closure.
final class LockedBox<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var _value: Value
    init(_ value: Value) { _value = value }
    var value: Value { lock.withLock { _value } }
    func mutate(_ change: (inout Value) -> Void) { lock.withLock { change(&_value) } }
}
