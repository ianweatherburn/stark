import Foundation
import Testing
@testable import PlexKit
import StarkCore

@Suite struct PlexItemActionsTests {
    func client(_ transport: RecordingPlexTransport) -> PlexMediaServerClient {
        PlexMediaServerClient(transport: transport, identity: PlexClientIdentity(clientIdentifier: "stark-test", version: "0.6.0"),
                              baseURL: URL(string: "http://plex.lan:32400")!, token: "t")
    }

    @Test func readsArtworkChoices() throws {
        let envelope = try JSONDecoder().decode(PlexArtworkEnvelope.self, from: Data("""
        {"MediaContainer":{"size":3,"Metadata":[
          {"key":"https://metadata-static.plex.tv/a.jpg","ratingKey":"https://metadata-static.plex.tv/a.jpg","selected":true,
           "thumb":"https://metadata-static.plex.tv/a.jpg","provider":"com.plexapp.agents.themoviedb"},
          {"key":"/library/metadata/42/file?url=upload%3A%2F%2Fposters%2Fabc","ratingKey":"upload://posters/abc","selected":"0",
           "thumb":"/library/metadata/42/file?url=upload%3A%2F%2Fposters%2Fabc"},
          {"key":"/x","selected":false}]}}
        """.utf8))
        let options = PlexMediaServerClient.artwork(from: envelope)
        #expect(options.map(\.value) == ["https://metadata-static.plex.tv/a.jpg", "upload://posters/abc"])
        #expect(options[0].selected)
        #expect(options[1].selected == false)
        #expect(options[1].preview == "/library/metadata/42/file?url=upload%3A%2F%2Fposters%2Fabc")
    }

    @Test func itemActionsUseTheRightCalls() async throws {
        let transport = RecordingPlexTransport()
        let plex = client(transport)
        try await plex.refreshItem(ratingKey: "42")
        try await plex.analyzeItem(ratingKey: "42")
        try await plex.useArtwork(ratingKey: "42", kind: .poster, value: "upload://posters/abc")
        try await plex.useArtwork(ratingKey: "42", kind: .backdrop, value: "https://image.tmdb.org/b.jpg")
        try await plex.uploadArtwork(ratingKey: "42", kind: .poster, image: Data([0xFF, 0xD8, 0xFF, 0x00]), format: .jpeg)
        await #expect(throws: ServerClientError.self) { try await plex.refreshItem(ratingKey: "../42") }
        await #expect(throws: ServerClientError.self) { try await plex.artworkPreview("file:///etc/passwd", kind: .poster) }
        let sent = transport.sent.map { "\($0.method) \($0.url.path())\($0.url.query().map { "?\($0)" } ?? "")" }
        #expect(sent == [
            "PUT /library/metadata/42/refresh", "PUT /library/metadata/42/analyze",
            "PUT /library/metadata/42/poster?url=upload://posters/abc", "PUT /library/metadata/42/art?url=https://image.tmdb.org/b.jpg",
            "POST /library/metadata/42/posters",
        ])
        #expect(transport.sent.last?.headers.contains { $0.name == "Content-Type" && $0.value == "image/jpeg" } == true)
        #expect(transport.sent.last?.body?.count == 4)
    }

    @Test func sniffsImageFormats() {
        #expect(ImageFormat.sniff(Data([0xFF, 0xD8, 0xFF, 0xE0])) == .jpeg)
        #expect(ImageFormat.sniff(Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0])) == .png)
        #expect(ImageFormat.sniff(Data("RIFF\u{0}\u{0}\u{0}\u{0}WEBPVP8 ".utf8)) == .webp)
        #expect(ImageFormat.sniff(Data("<svg>".utf8)) == nil)
    }
}
