import Foundation
import Testing
@testable import PlexKit
import StarkCore

@Suite struct PlexWebhookTests {
    static let json = """
    {"event":"library.new","user":true,"owner":true,
     "Account":{"id":1,"thumb":"https://plex.tv/users/x/avatar","title":"ian"},
     "Server":{"title":"RIVENDELL","uuid":"abc123"},
     "Player":{"local":false,"publicAddress":"203.0.113.9","title":"Apple TV","uuid":"p1"},
     "Metadata":{"type":"episode","title":"Pilot","grandparentTitle":"Severance","parentIndex":1,"index":1,"librarySectionTitle":"TV Shows","addedAt":1700000000}}
    """

    static func multipart(boundary: String, payload: String, withThumb: Bool) -> Data {
        var body = Data()
        body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"payload\"\r\nContent-Type: application/json\r\n\r\n".utf8))
        body.append(Data(payload.utf8))
        body.append(Data("\r\n".utf8))
        if withThumb {
            body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"thumb\"; filename=\"poster.jpg\"\r\nContent-Type: image/jpeg\r\n\r\n".utf8))
            body.append(Data([0xFF, 0xD8, 0x2D, 0x2D, 0x0D, 0x0A, 0xFF, 0xD9]))
            body.append(Data("\r\n".utf8))
        }
        body.append(Data("--\(boundary)--\r\n".utf8))
        return body
    }

    @Test(arguments: [false, true])
    func parsesMultipart(withThumb: Bool) throws {
        let boundary = "------------------------abcdef0123456789"
        let body = Self.multipart(boundary: boundary, payload: Self.json, withThumb: withThumb)
        let payload = try PlexWebhookParser.parse(body: body, contentType: "multipart/form-data; boundary=\(boundary)")
        #expect(payload.knownEvent == .libraryNew)
        #expect(payload.server?.uuid == "abc123")
        #expect(payload.account?.title == "ian")
        #expect(payload.player?.local == false)
        #expect(payload.metadata?.displayTitle == "Severance · S1E1 · Pilot")
    }

    @Test func quotedBoundary() throws {
        let body = Self.multipart(boundary: "xyz", payload: Self.json, withThumb: false)
        let payload = try PlexWebhookParser.parse(body: body, contentType: "multipart/form-data; boundary=\"xyz\"")
        #expect(payload.event == "library.new")
    }

    @Test func rejectsOtherBodies() {
        #expect(throws: PlexWebhookError.notMultipart) {
            try PlexWebhookParser.parse(body: Data(Self.json.utf8), contentType: "application/json")
        }
        #expect(throws: PlexWebhookError.missingPayload) {
            try PlexWebhookParser.parse(body: Data("--b\r\n\r\n--b--".utf8), contentType: "multipart/form-data; boundary=b")
        }
    }

    @Test func unknownEventsAndFieldsAreKept() throws {
        let payload = try JSONDecoder().decode(PlexWebhookPayload.self, from: Data(#"{"event":"media.future","rating":"8","Server":{"uuid":1}}"#.utf8))
        #expect(payload.knownEvent == nil)
        #expect(payload.rating == 8)
        #expect(payload.server == nil) // wrong type is ignored, not fatal
    }

    @Test func playbackEvents() {
        #expect(PlexWebhookEvent.mediaPlay.isPlayback)
        #expect(PlexWebhookEvent.playbackStarted.isPlayback)
        #expect(!PlexWebhookEvent.libraryNew.isPlayback)
    }
}

@Suite struct PlexSessionsTests {
    static let sample = """
    {"MediaContainer":{"size":2,"Metadata":[
      {"sessionKey":"12","type":"episode","title":"Pilot","grandparentTitle":"Severance","parentIndex":1,"index":1,
       "viewOffset":600000,"duration":3000000,"grandparentThumb":"/library/metadata/5/thumb/1700",
       "User":{"title":"ian"},
       "Player":{"title":"Living Room","product":"Plex for Apple TV","platform":"tvOS","state":"paused","address":"192.168.0.20","local":true},
       "Session":{"id":"s-1","bandwidth":21000,"location":"lan"},
       "Media":[{"videoResolution":"4k","videoCodec":"hevc","audioCodec":"eac3","audioChannels":6,"bitrate":20000,"container":"mkv"}]},
      {"sessionKey":"13","type":"movie","title":"Heat","year":1995,"thumb":"/library/metadata/9/thumb/1",
       "User":{"title":"friend"},
       "Player":{"title":"iPhone","product":"Plex for iOS","state":"playing","address":"10.0.0.2","remotePublicAddress":"198.51.100.4","local":"0"},
       "Session":{"id":"s-2","bandwidth":"4000","location":"wan"},
       "TranscodeSession":{"videoDecision":"transcode","audioDecision":"copy","speed":"2.5","transcodeHwFullPipeline":true,"height":720,"videoCodec":"h264","container":"mpegts"},
       "Media":[{"videoResolution":"1080","videoCodec":"h264","audioCodec":"aac","audioChannels":2,"bitrate":8000,"container":"mp4"}]}
    ]}}
    """

    @Test func mapsSessions() throws {
        let items = try JSONDecoder().decode(PlexSessionsEnvelope.self, from: Data(Self.sample.utf8)).MediaContainer.Metadata ?? []
        let sessions = items.map { PlexMediaServerClient.session(from: $0, serverID: "srv", posterPath: { "/poster?p=\($0)" }) }
        #expect(sessions.count == 2)
        let episode = sessions[0]
        #expect(episode.id == "srv:s-1")
        #expect(episode.state == .paused)
        #expect(episode.subtitle == "Severance · S1 E1")
        #expect(episode.decision == .directPlay)
        #expect(episode.video?.source == "4K HEVC")
        #expect(episode.audio?.source == "EAC3 5.1")
        #expect(episode.positionSeconds == 600)
        #expect(episode.player.local == true)
        #expect(episode.posterPath == "/poster?p=/library/metadata/5/thumb/1700")
        let movie = sessions[1]
        #expect(movie.subtitle == "1995")
        #expect(movie.decision == .transcode)
        #expect(movie.video?.output == "720p H264")
        #expect(movie.video?.transcoding == true)
        #expect(movie.audio?.transcoding == false)
        #expect(movie.transcodeSpeed == 2.5)
        #expect(movie.hardwareTranscode == true)
        #expect(movie.player.local == false)
        #expect(movie.player.address == "198.51.100.4")
        #expect(movie.bitrateKbps == 4000)
    }

    @Test(arguments: [
        ("/library/metadata/5/thumb/1700", true),
        ("/library/metadata/5/art", true),
        ("http://evil.example/x", false),
        ("/library/../identity", false),
        ("/identity", false),
        ("/library/x?X-Plex-Token=1", false),
    ])
    func imagePaths(path: String, allowed: Bool) {
        #expect(PlexMediaServerClient.isImagePath(path) == allowed)
    }
}
