import Foundation
import Testing
@testable import StarkServerKit
import StarkCore

@Suite struct LinksAndSearchTests {
    @Test func linkSettingsDefaultToShown() throws {
        let partial = try JSONDecoder().decode(LinkSettings.self, from: Data(#"{"tvdb":false}"#.utf8))
        #expect(partial == LinkSettings(tvdb: false))
        #expect(partial.imdb && partial.openInServer && !partial.tvdb)
    }

    @Test func searchTextIsTrimmedAndBounded() {
        #expect(SearchHit.cleanQuery("  heat ") == "heat")
        #expect(SearchHit.cleanQuery("h") == nil)
        #expect(SearchHit.cleanQuery(String(repeating: "a", count: 101)) == nil)
        #expect(SearchHit.cleanQuery(nil) == nil)
    }

    @Test func openInAddresses() {
        #expect(ServerManager.plexWebURL(machineIdentifier: "abc123", ratingKey: "42")
            == "https://app.plex.tv/desktop/#!/server/abc123/details?key=%2Flibrary%2Fmetadata%2F42")
        #expect(ServerManager.plexWebURL(machineIdentifier: "abc", ratingKey: "4/2") == nil)
        #expect(ServerManager.siloWebURL(base: URL(string: "http://silo.lan:8096")!, contentID: "m:1") == "http://silo.lan:8096/item/m%3A1")
    }

    @Test func base64URLHasNoPadding() {
        #expect(Data([0xFB, 0xFF]).base64URL == "-_8")
    }
}
