import Foundation
import Testing
@testable import PlexKit
import StarkCore

@Suite struct PlexFeaturesTests {
    @Test func librariesKeepMoviesAndTV() throws {
        let envelope = try JSONDecoder().decode(PlexSectionsEnvelope.self, from: Data("""
        {"MediaContainer":{"Directory":[
          {"key":"1","type":"movie","title":"Movies","createdAt":1600000000},
          {"key":"2","type":"show","title":"TV Shows","createdAt":"1500000000"},
          {"key":"3","type":"artist","title":"Music"}]}}
        """.utf8))
        let libraries = PlexMediaServerClient.libraries(envelope.MediaContainer.Directory ?? [])
        #expect(libraries.map(\.id) == ["1", "2"])
        #expect(libraries[0].createdAt == Date(timeIntervalSince1970: 1_600_000_000))
        #expect(libraries[1].kind == "show")
    }

    @Test func fileSizesAddUpEveryPart() throws {
        let page = try JSONDecoder().decode(PlexPageEnvelope.self, from: Data("""
        {"MediaContainer":{"totalSize":1,"Metadata":[{"ratingKey":"9","type":"movie","Media":[
          {"Part":[{"size":1000},{"size":"500"}]},{"Part":[{"size":250}]}]}]}}
        """.utf8))
        #expect(PlexMediaServerClient.fileSize(page.MediaContainer.Metadata![0]) == 1750)
        #expect(page.MediaContainer.totalSize?.value == 1)
    }

    @Test func recentlyAddedUsesTheShowsArtwork() throws {
        let page = try JSONDecoder().decode(PlexPageEnvelope.self, from: Data("""
        {"MediaContainer":{"Metadata":[
          {"ratingKey":"5","type":"episode","title":"Pilot","grandparentTitle":"Severance","parentIndex":1,"index":1,
           "thumb":"/e","grandparentThumb":"/show","grandparentArt":"/showart","addedAt":200},
          {"ratingKey":"6","type":"movie","title":"Dune","year":2021,"thumb":"/m","art":"/mart","addedAt":100}]}}
        """.utf8))
        let items = PlexMediaServerClient.added(page.MediaContainer.Metadata ?? [], limit: 10) { "p:\($0)" }
        #expect(items.map(\.id) == ["5", "6"])
        #expect(items[0].show == "Severance" && items[0].season == 1 && items[0].posterPath == "p:/show" && items[0].backdropPath == "p:/showart")
        #expect(items[1].kind == "movie" && items[1].year == 2021 && items[1].backdropPath == "p:/mart")
    }

    @Test func recentlyAddedListsACopyInTwoLibrariesOnce() throws {
        let page = try JSONDecoder().decode(PlexPageEnvelope.self, from: Data("""
        {"MediaContainer":{"Metadata":[
          {"ratingKey":"7","type":"movie","title":"Dune","year":2021,"guid":"plex://movie/abc","addedAt":300},
          {"ratingKey":"8","type":"movie","title":"Heat","year":1995,"guid":"plex://movie/def","addedAt":200},
          {"ratingKey":"9","type":"movie","title":"Dune","year":2021,"guid":"plex://movie/abc","addedAt":100}]}}
        """.utf8))
        let items = PlexMediaServerClient.added(page.MediaContainer.Metadata ?? [], limit: 10, libraryOf: ["7": "Movies 4K", "8": "Movies", "9": "Movies"]) { "p:\($0)" }
        #expect(items.map(\.id) == ["7", "8"])
        #expect(items[0].libraries == ["Movies 4K", "Movies"])
        #expect(items[1].libraries == nil)
    }

    @Test func addedEpisodesKeepOneShowSinceATime() throws {
        let page = try JSONDecoder().decode(PlexPageEnvelope.self, from: Data("""
        {"MediaContainer":{"Metadata":[
          {"ratingKey":"11","type":"episode","title":"Day 3","grandparentRatingKey":"500","grandparentTitle":"The Summit","parentIndex":1,"index":3,"addedAt":2000,"grandparentThumb":"/g"},
          {"ratingKey":"12","type":"episode","title":"Other","grandparentRatingKey":"600","parentIndex":1,"index":1,"addedAt":2000},
          {"ratingKey":"10","type":"episode","title":"Day 1","grandparentRatingKey":"500","parentIndex":"1","index":"1","addedAt":500}
        ]}}
        """.utf8))
        let found = PlexMediaServerClient.addedEpisodes(page.MediaContainer.Metadata ?? [], showKey: "500", since: Date(timeIntervalSince1970: 1000), library: "Shows")
        #expect(found == [PlexAddedEpisode(ratingKey: "11", title: "Day 3", show: "The Summit", season: 1, episode: 3,
                                           addedAt: Date(timeIntervalSince1970: 2000), poster: "/g", library: "Shows")])
    }
}
