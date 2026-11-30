import Foundation
import StarkCore
import Testing
@testable import PlexKit

@Suite struct PlexLibraryTests {
    static let episode = """
    {"MediaContainer":{"Metadata":[{"ratingKey":"77","type":"episode","title":"The Getaway","grandparentTitle":"Silo","grandparentRatingKey":"70",
      "parentIndex":1,"index":9,"summary":"Racked with guilt, Billings sets off.","grandparentThumb":"/library/metadata/70/thumb/1",
      "duration":2631000,"originallyAvailableAt":"2023-06-22","addedAt":1781740800,"year":2023,
      "Director":[{"tag":"Adam Bernstein"}],"Writer":[{"tag":"Lekethia Dalcoe"}],
      "Role":[{"id":5,"tag":"Guest Star","role":"Someone","thumb":"https://metadata-static.plex.tv/a/people/guest.jpg"}],
      "Media":[{"bitrate":11736,"width":1920,"height":960,"aspectRatio":1.85,"videoResolution":"1080","videoCodec":"h264","container":"mkv",
        "Part":[{"file":"/mnt/plex/shows/Silo (2023)/Season 01/Silo - S01E09.mkv","size":3865470566,"container":"mkv","Stream":[
          {"streamType":1,"codec":"h264","bitrate":10200,"frameRate":23.976,"bitDepth":8,"chromaSubsampling":"4:2:0"},
          {"streamType":2,"codec":"eac3","channels":6,"language":"French","bitrate":768},
          {"streamType":2,"codec":"eac3","channels":6,"language":"English","bitrate":768,"samplingRate":48000},
          {"streamType":3,"codec":"srt","language":"French","forced":true},
          {"streamType":3,"codec":"srt","language":"French"}]}]}]}]}}
    """

    @Test func mapsEpisodeDetails() throws {
        let item = try #require(try JSONDecoder().decode(PlexItemEnvelope.self, from: Data(Self.episode.utf8)).MediaContainer.Metadata?.first)
        let showRole = PlexTag(id: Lenient(4), tag: "Rebecca Ferguson", role: "Juliette", thumb: "/library/metadata/70/person/4")
        let details = PlexMediaServerClient.details(from: item, roles: [showRole] + (item.Role ?? []), posterPath: { "/p?\($0)" })
        #expect(details.title == "Silo")
        #expect(details.subtitle == "S1 · E9 – The Getaway")
        #expect(details.posterPath == "/p?/library/metadata/70/thumb/1")
        #expect(details.durationSeconds == 2631)
        #expect(details.directors == ["Adam Bernstein"])
        #expect(details.cast.map(\.name) == ["Rebecca Ferguson", "Guest Star"])
        let file = try #require(details.files.first)
        #expect(file.name == "Silo - S01E09.mkv")
        #expect(file.folder == "/mnt/plex/shows/Silo (2023)/Season 01")
        #expect(file.resolution == "1920x960, 1.85")
        #expect(file.video == "1080p, H264, 10200 kbps, 23.976 fps, 8 bit, 4:2:0")
        #expect(file.audio == ["French, EAC3 5.1, 768 kbps", "English, EAC3 5.1, 48 kHz, 768 kbps"])
        #expect(file.subtitles == ["French Forced, SRT", "French, SRT"])
    }

    @Test func castPhotosOnlyFromPlexImageHosts() {
        #expect(PlexMediaServerClient.isImagePath("https://metadata-static.plex.tv/a/people/guest.jpg"))
        #expect(PlexMediaServerClient.isImagePath("/library/metadata/70/thumb/1"))
        #expect(!PlexMediaServerClient.isImagePath("https://evil.example/a.jpg"))
        #expect(!PlexMediaServerClient.isImagePath("http://metadata-static.plex.tv/a.jpg"))
        #expect(!PlexMediaServerClient.isImagePath("https://metadata-static.plex.tv:8443/a.jpg"))
        #expect(!PlexMediaServerClient.isImagePath("https://metadata-static.plex.tv/a.jpg?x=1"))
    }
}

/// Answers Plex's sessions and library requests and counts library reads.
final class StubPlexTransport: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var _libraryReads = 0
    var libraryReads: Int { lock.withLock { _libraryReads } }

    func send(_ request: HTTPRequestData) async throws -> HTTPResponseData {
        if request.url.path.hasSuffix("/status/sessions") {
            return HTTPResponseData(status: 200, body: Data(PlexSessionsTests.sample.utf8))
        }
        lock.withLock { _libraryReads += 1 }
        return HTTPResponseData(status: 200, body: Data(PlexSessionsTests.library.utf8))
    }
}

@Suite struct PlexSourceCacheTests {
    @Test func transcodeSourceIsReadOncePerStream() async throws {
        let transport = StubPlexTransport()
        let client = PlexMediaServerClient(
            transport: transport, identity: PlexClientIdentity(clientIdentifier: "test", version: "0"),
            baseURL: URL(string: "http://plex.local:32400")!, token: "t"
        )
        let cache = PlexSourceCache()
        for _ in 0..<3 {
            let sessions = try await client.sessions(serverID: "srv", posterPath: { $0 }, sourceCache: cache)
            #expect(sessions[1].video?.source == "1080p H264 HDR10")
        }
        #expect(transport.libraryReads == 1)
        #expect(await cache.count == 1)
    }
}
