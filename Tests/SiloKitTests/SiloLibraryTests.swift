import Foundation
import Testing
@testable import SiloKit
import StarkCore

@Suite struct SiloLibraryTests {
    static let movie = """
    {"content_id":"movie:heat-1995","type":"movie","title":"Heat","year":1995,"overview":"A crew of thieves.","poster_url":"/api/v2/images/p1?sig=abc",
     "duration_seconds":10200,"release_date":"1995-12-15","added_at":"2026-06-18T10:00:00.000Z","genres":["Crime"],"studios":["Warner Bros."],
     "crew":[{"name":"Michael Mann","job":"Director"},{"name":"Michael Mann","job":"Writer"}],
     "cast":[{"person_id":"2","name":"Robert De Niro","character":"Neil","order":1,"photo_url":"https://image.tmdb.org/x.jpg"},
             {"person_id":"1","name":"Al Pacino","character":"Vincent","order":0,"photo_url":"/api/v2/images/person1?sig=x"}],
     "versions":[{"file_name":"Heat (1995).mkv","file_path":"/media/movies/Heat (1995)/Heat (1995).mkv","file_size":12000000000,"bitrate":9800,
       "container":"mkv","resolution":"2160p","video_tracks":[{"codec":"hevc","width":3840,"height":1600,"aspect_ratio":"2.40","bitrate":9000000,
       "frame_rate":"23.976","bit_depth":10,"pixel_format":"yuv420p10le","video_range_type":"HDR10"}],
       "audio_tracks":[{"codec":"dts","channels":8,"language":"English","bitrate":1536000,"sample_rate":48000,"bit_depth":24}],
       "subtitle_tracks":[{"codec":"pgs","language":"English","forced":false}]}]}
    """

    @Test func mapsMovieDetails() throws {
        let item = try JSONDecoder().decode(SiloItemDetail.self, from: Data(Self.movie.utf8))
        let details = SiloClient.details(from: item, posterPath: { "/p?\($0)" })
        #expect(details.title == "Heat")
        #expect(details.posterPath == "/p?/api/v2/images/p1?sig=abc")
        #expect(details.directors == ["Michael Mann"])
        #expect(details.writers == ["Michael Mann"])
        #expect(details.cast.map(\.name) == ["Al Pacino", "Robert De Niro"])
        #expect(details.cast[0].photoPath == "/p?/api/v2/images/person1?sig=x")
        #expect(details.cast[1].photoPath == nil) // other hosts are not fetched
        let file = try #require(details.files.first)
        #expect(file.folder == "/media/movies/Heat (1995)")
        #expect(file.resolution == "3840x1600, 2.40")
        #expect(file.video == "2160p, HEVC, 9000 kbps, 23.976 fps, 10 bit, 4:2:0, HDR10")
        #expect(file.audio == ["English, DTS 7.1, 48/24, 1536 kbps"])
        #expect(file.subtitles == ["English, PGS"])
    }

    @Test func idsCannotChangeThePath() {
        #expect(SiloClient.isSafeID("movie:heat-1995"))
        #expect(SiloClient.isSafeID("3fa85f64-5717-4562-b3fc-2c963f66afa6"))
        #expect(!SiloClient.isSafeID("../admin"))
        #expect(!SiloClient.isSafeID("a/b"))
        #expect(!SiloClient.isSafeID("a?b"))
        #expect(!SiloClient.isSafeID(""))
    }
}
