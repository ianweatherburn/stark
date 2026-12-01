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
      {"sessionKey":"12","ratingKey":"5","type":"episode","title":"Pilot","grandparentTitle":"Severance","parentIndex":1,"index":1,
       "viewOffset":600000,"duration":3000000,"grandparentThumb":"/library/metadata/5/thumb/1700",
       "User":{"title":"ian"},
       "Player":{"title":"Living Room","product":"Plex for Apple TV","platform":"tvOS","state":"paused","address":"192.168.0.20","local":true},
       "Session":{"id":"s-1","bandwidth":21000,"location":"lan"},
       "Media":[{"id":7,"videoResolution":"4k","videoCodec":"hevc","audioCodec":"eac3","audioChannels":6,"bitrate":20000,"container":"mkv",
         "Part":[{"Stream":[{"streamType":2,"codec":"eac3","language":"English","selected":true},{"streamType":3,"codec":"srt","language":"English"}]}]}]},
      {"sessionKey":"13","ratingKey":"9","type":"movie","title":"The Odyssey","year":2026,"thumb":"/library/metadata/9/thumb/1",
       "User":{"title":"Salma Chan"},
       "Player":{"title":"AI PONT","product":"Plex for Android (TV)","version":"2026.23.1","platform":"Android","platformVersion":"14",
         "state":"paused","address":"10.0.0.2","remotePublicAddress":"41.60.131.22","local":"0","secure":true,"relayed":false},
       "Session":{"id":"s-2","bandwidth":"1500","location":"wan"},
       "TranscodeSession":{"videoDecision":"transcode","audioDecision":"transcode","throttled":true,"speed":"0","transcodeHwDecoding":"vaapi",
         "transcodeHwEncoding":"vaapi","transcodeHwFullPipeline":false,"sourceVideoCodec":"h264","sourceAudioCodec":"dca","videoCodec":"h264",
         "audioCodec":"mp3","audioChannels":2,"container":"mkv"},
       "Media":[{"id":11,"videoResolution":"sd","videoCodec":"h264","audioCodec":"mp3","audioChannels":2,"bitrate":1500,"container":"mkv",
         "Part":[{"Stream":[{"streamType":2,"codec":"mp3","language":"English","selected":true},{"streamType":3,"codec":"srt","language":"English","selected":true,"burn":"1"}]}]}]}
    ]}}
    """

    static let library = """
    {"MediaContainer":{"Metadata":[{"Media":[
      {"id":10,"videoResolution":"4k","videoCodec":"hevc","audioCodec":"truehd","audioChannels":8,"container":"mkv"},
      {"id":11,"videoResolution":"1080","videoCodec":"h264","audioCodec":"dca","audioChannels":6,"container":"mkv",
       "Part":[{"Stream":[{"streamType":1,"codec":"h264","colorTrc":"smpte2084"},{"streamType":2,"codec":"dca","samplingRate":48000,"bitDepth":24,"selected":true}]}]}
    ]}]}}
    """

    @Test func mapsSessions() throws {
        let items = try JSONDecoder().decode(PlexSessionsEnvelope.self, from: Data(Self.sample.utf8)).MediaContainer.Metadata ?? []
        let library = try JSONDecoder().decode(PlexMetadataEnvelope.self, from: Data(Self.library.utf8)).MediaContainer.Metadata?.first?.Media ?? []
        let source = library.first { $0.id?.value == items[1].Media?.first?.id?.value }
        let poster: (String) -> String? = { "/poster?p=\($0)" }
        let episode = PlexMediaServerClient.session(from: items[0], serverID: "srv", posterPath: poster)
        #expect(episode.id == "srv:s-1")
        #expect(episode.state == .paused)
        #expect(episode.subtitle == "Severance · S1 E1")
        #expect(episode.decision == .directPlay)
        #expect(episode.video?.source == "4K HEVC")
        #expect(episode.audio?.source == "EAC3 5.1")
        #expect(episode.audio?.language == "English")
        #expect(episode.container?.transcoding == false)
        #expect(episode.positionSeconds == 600)
        #expect(episode.player.local == true)
        #expect(episode.posterPath == "/poster?p=/library/metadata/5/thumb/1700")
        // The one subtitle the session lists is in use even without Plex's selected mark.
        #expect(episode.subtitles?.source == "SRT")
        #expect(episode.subtitles?.language == "English")
        #expect(episode.subtitles?.output == nil)

        // While transcoding, Plex's session describes the output; the source comes from the library.
        let movie = PlexMediaServerClient.session(from: items[1], source: source, serverID: "srv", posterPath: poster)
        #expect(movie.subtitle == "2026")
        #expect(movie.decision == .transcode)
        #expect(movie.video?.source == "1080p H264 HDR10")
        #expect(movie.video?.output == "SD H264")
        #expect(movie.video?.hardwareDecode == true)
        #expect(movie.video?.hardwareEncode == true)
        #expect(movie.audio?.source == "DTS 48/24 5.1")
        #expect(movie.audio?.output == "MP3 Stereo")
        #expect(movie.audio?.transcoding == true)
        #expect(movie.container?.source == "MKV")
        #expect(movie.container?.output == "MKV")
        #expect(movie.subtitles?.output == "Burned in")
        #expect(movie.throttled == true)
        #expect(movie.hardwareTranscode == true)
        #expect(movie.player.local == false)
        #expect(movie.player.address == "41.60.131.22")
        #expect(movie.player.version == "2026.23.1")
        #expect(movie.player.platformVersion == "14")
        #expect(movie.player.secure == true)
        #expect(movie.bitrateKbps == 1500)

        // Without the library details, the transcoder's own source codecs are used.
        let fallback = PlexMediaServerClient.session(from: items[1], serverID: "srv", posterPath: poster)
        #expect(fallback.video?.source == "H264")
        #expect(fallback.audio?.source == "DTS")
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
