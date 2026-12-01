import Foundation
import Testing
@testable import SiloKit
import StarkCore

@Suite struct SiloSessionsTests {
    static let sample = """
    {"items":[{"session_id":"abc","user_id":"u1","username":"ian","profile_id":"p1","profile_name":"Ian",
      "media_file_id":"f","requested_media_file_id":"f","media_title":"Pilot","media_type":"episode",
      "series_title":"Severance","season_number":1,"episode_number":2,"play_method":"transcode",
      "effective_play_method":"transcode","video_decision":"transcode","reporting_node":"n","file_duration":3000,
      "started_at":"2026-11-29T10:00:00.123Z","updated_at":"2026-11-29T10:05:00.000Z","position_seconds":300.5,
      "is_paused":false,"has_playback_control":true,"stream_location":"remote","audio_track_index":0,
      "transcode_audio":false,"stream_bitrate_kbps":6000,"target_bitrate_kbps":6000,"source_bitrate_kbps":20000,
      "source_audio_channels":6,"subtitle":null,"source_video_resolution":"2160p","source_video_codec":"hevc",
      "target_resolution":"1080p","target_video_codec":"h264","source_audio_codec":"eac3","client_label":"Safari on Mac",
      "client_ip":"198.51.100.7","source_container":"mkv","output_container":"fmp4","transcode_hw_accel":"vaapi",
      "poster_url":"/api/v2/artwork/1?sig=x"}],"page":{"has_more":false}}
    """

    @Test func mapsSessions() throws {
        let page = try JSONDecoder().decode(SiloSessionsPage.self, from: Data(Self.sample.utf8))
        let session = SiloClient.session(from: page.items[0], serverID: "silo", posterPath: { "/poster?p=\($0)" })
        #expect(session.id == "silo:abc")
        #expect(session.user == "ian · Ian")
        #expect(session.subtitle == "Severance · S1 E2")
        #expect(session.state == .playing)
        #expect(session.decision == .transcode)
        #expect(session.video?.source == "2160p HEVC")
        #expect(session.video?.output == "1080p H264")
        #expect(session.audio?.transcoding == false)
        #expect(session.player.local == false)
        #expect(session.location == "wan")
        #expect(session.hardwareTranscode == true)
        #expect(session.bitrateKbps == 6000)
        #expect(session.startedAt != nil)
        #expect(session.posterPath == "/poster?p=/api/v2/artwork/1?sig=x")
    }

    @Test(arguments: [
        ("/api/v2/artwork/1?sig=x", true),
        ("//evil.example/api/x", false),
        ("http://evil.example/api/x", false),
        ("/api/../admin", false),
        ("/web/index.html", false),
    ])
    func imagePaths(path: String, allowed: Bool) {
        #expect(SiloClient.isImagePath(path) == allowed)
    }

    @Test func subtitlesInWords() throws {
        let burned = SiloClient.subtitleTrack(.init(codec: "hdmv_pgs_subtitle", delivery: "burn_in", format: nil, language: "en", forced: true, hearing_impaired: nil, source: "embedded"))
        #expect(burned.source == "PGS (forced)")
        #expect(burned.output == "Burned in")
        #expect(burned.transcoding)
        #expect(burned.language == "en")
        let sidecar = SiloClient.subtitleTrack(.init(codec: "subrip", delivery: "sidecar", format: "webvtt", language: nil, forced: nil, hearing_impaired: true, source: "external"))
        #expect(sidecar.source == "SRT (SDH, external file)")
        #expect(sidecar.output == "WebVTT")
        #expect(!sidecar.transcoding)
    }
}
