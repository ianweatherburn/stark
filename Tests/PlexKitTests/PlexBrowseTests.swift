import Foundation
import Testing
@testable import PlexKit
import StarkCore

@Suite struct PlexBrowseTests {
    @Test func pagesShowsSeasonsAndCollections() throws {
        let envelope = try JSONDecoder().decode(PlexPageEnvelope.self, from: Data("""
        {"MediaContainer":{"totalSize":250,"size":3,"Metadata":[
          {"ratingKey":"10","type":"show","title":"The Act","titleSort":"Act","childCount":1,"thumb":"/t/10"},
          {"ratingKey":"11","type":"season","title":"Season 2","index":2,"leafCount":8,"parentThumb":"/t/p"},
          {"ratingKey":"12","type":"collection","title":"Trakt Trending","childCount":15},
          {"ratingKey":"13","type":"track","title":"Song"}]}}
        """.utf8)).MediaContainer
        let page = PlexMediaServerClient.page(envelope, start: 100) { "p:\($0)" }
        #expect(page.items.map(\.kind) == ["show", "season", "collection"])
        #expect(page.items[0].sortTitle == "Act" && page.items[0].count == 1 && page.items[0].posterPath == "p:/t/10")
        #expect(page.items[1].index == 2 && page.items[1].count == 8 && page.items[1].posterPath == "p:/t/p")
        #expect(page.next == "104" && page.total == 250)
        let last = PlexMediaServerClient.page(envelope, start: 247) { $0 }
        #expect(last.next == nil)
    }

    @Test func filterValuesAndSafety() {
        #expect(PlexMediaServerClient.lastPathPart("/library/sections/1/genre/123") == "123")
        #expect(PlexMediaServerClient.lastPathPart("4k") == "4k")
        #expect(PlexMediaServerClient.isSafeFilter("audioLanguage"))
        #expect(!PlexMediaServerClient.isSafeFilter("../x"))
        #expect(PlexMediaServerClient.isSafeFilter("episode.resolution"))
        #expect(!PlexMediaServerClient.isSafeFilter(".resolution"))
        #expect(!PlexMediaServerClient.isSafeFilter("a..b"))
        #expect(!PlexMediaServerClient.isSafeValue("a&b=c"))
    }

    @Test func resolutionFilterIsAddedWhenMissing() {
        let listed = [BrowseFilter(key: "genre", title: "Genre", kind: "list"), BrowseFilter(key: "unwatched", title: "Unwatched", kind: "boolean")]
        let movies = PlexMediaServerClient.withResolution(listed, shows: false)
        #expect(movies.map(\.key) == ["genre", "resolution", "unwatched"])
        let shows = PlexMediaServerClient.withResolution(listed, shows: true)
        #expect(shows.map(\.key) == ["episode.resolution", "genre", "unwatched"])
        #expect(shows[0].title == "Episode resolution")
        let already = listed + [BrowseFilter(key: "resolution", title: "Resolution", kind: "list")]
        #expect(PlexMediaServerClient.withResolution(already, shows: false) == already)
    }

    @Test func resolutionLabels() {
        #expect(Resolution.label("4k") == "4K")
        #expect(Resolution.label("1080") == "1080p")
        #expect(Resolution.label("sd") == "SD")
        #expect(Resolution.label("2160p") == "4K")
        #expect(Resolution.label(nil) == nil)
    }
}
